// Turns a stretch of speech into text with Qwen3-ASR, on this Mac. Runs beside Dive so that the model's memory can be
// given back at any time and a fault in it never takes Dive down. It has no permissions of its own, opens no network
// connection and no microphone: sound arrives on stdin, text leaves on stdout. It ends when stdin closes.
//
// Request:  u32 id, u32 bytes of context, u32 bytes of draft, u32 samples; then the three of them (UTF-8, UTF-8, float32 at 16 kHz)
//           The draft is what was made of the sound so far. The model checks it in one go and writes only where it disagrees, so the
//           result is the same as without a draft, in a fraction of the time.
// Reply:    id \t milliseconds \t how sure (0-1) \t language \t text \n      A request overtaken by a newer one is answered with "-".
#include "llama.h"
#include "mtmd-helper.h"
#include "mtmd.h"
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

struct Ask { uint32_t id = 0; std::string context, draft; std::vector<float> sound; };
static std::mutex gate; static std::condition_variable bell; static Ask next_; static bool waiting = false, over = false;
static std::atomic<uint32_t> newest{0};

static bool all(void * p, size_t n) {
    char * c = (char *) p;
    while (n) { ssize_t k = read(0, c, n); if (k <= 0) return false; c += k; n -= k; }
    return true;
}
static void listen() {
    for (;;) {
        uint32_t h[4];
        if (!all(h, sizeof h) || h[1] > 200000 || h[2] > 200000 || h[3] > 16000 * 120) break;
        Ask a; a.id = h[0]; a.context.resize(h[1]); a.draft.resize(h[2]); a.sound.resize(h[3]);
        if (!all(a.context.data(), h[1]) || !all(a.draft.data(), h[2]) || !all(a.sound.data(), h[3] * 4)) break;
        std::lock_guard<std::mutex> l(gate);
        if (waiting) { printf("%u\t0\t0\t\t-\n", next_.id); fflush(stdout); }
        next_ = std::move(a); waiting = true; newest = next_.id; bell.notify_one();
    }
    { std::lock_guard<std::mutex> l(gate); over = true; bell.notify_one(); }
    // Dive is gone. Do not finish anything first.
    _exit(0);
}
static void quiet(enum ggml_log_level l, const char * s, void *) { if (l == GGML_LOG_LEVEL_ERROR) fputs(s, stderr); }

int main(int argc, char ** argv) {
    if (argc < 3) { fprintf(stderr, "listener model.gguf mmproj.gguf\n"); return 2; }
    llama_log_set(quiet, nullptr); mtmd_helper_log_set(quiet, nullptr);
    std::thread(listen).detach();
    ggml_backend_load_all(); llama_backend_init();
    auto mp = llama_model_default_params(); mp.n_gpu_layers = 999;
    llama_model * model = llama_model_load_from_file(argv[1], mp);
    if (!model) { printf("!\tmodel\n"); return 3; }
    auto cp = llama_context_default_params(); cp.n_ctx = 4096; cp.n_batch = 2048; cp.n_ubatch = 1024; cp.no_perf = true;
    llama_context * ctx = llama_init_from_model(model, cp);
    auto ap = mtmd_context_params_default(); ap.use_gpu = true; ap.print_timings = false; ap.warmup = true;
    mtmd_context * ear = ctx ? mtmd_init_from_file(argv[2], model, ap) : nullptr;
    if (!ear || !mtmd_support_audio(ear)) { printf("!\tcontext\n"); return 3; }
    const llama_vocab * vocab = llama_model_get_vocab(model);
    const int nv = llama_vocab_n_tokens(vocab);
    printf("ready\n"); fflush(stdout);

    std::vector<llama_token> kept;   // The opening of the prompt (the context) stays in memory from one request to the next.
    for (;;) {
        Ask a;
        { std::unique_lock<std::mutex> l(gate); bell.wait(l, [] { return waiting || over; }); if (over) break; a = std::move(next_); waiting = false; }
        auto t0 = std::chrono::steady_clock::now();
        // Very short sounds give the encoder nothing to work with.
        if (a.sound.size() < 8000) a.sound.resize(8000, 0.f);
        std::string prompt = "<|im_start|>system\n" + a.context + "<|im_end|>\n<|im_start|>user\n" + mtmd_default_marker() + "<|im_end|>\n<|im_start|>assistant\nlanguage";
        mtmd_input_text text{prompt.c_str(), prompt.size(), false, true};
        mtmd_bitmap * sound = mtmd_bitmap_init_from_audio(a.sound.size(), a.sound.data());
        mtmd_input_chunks * parts = mtmd_input_chunks_init();
        const mtmd_bitmap * sounds[1] = {sound};
        bool ok = mtmd_tokenize(ear, parts, &text, sounds, 1) == 0, stale = false;
        llama_pos at = 0; std::string out; double sure = 0; int n = 0;
        size_t count = ok ? mtmd_input_chunks_size(parts) : 0, first = 0;
        std::vector<llama_token> head_;
        if (ok) {
            size_t k = 0; const mtmd_input_chunk * head = mtmd_input_chunks_get(parts, 0);
            const llama_token * t = mtmd_input_chunk_get_type(head) == MTMD_INPUT_CHUNK_TYPE_TEXT ? mtmd_input_chunk_get_tokens_text(head, &k) : nullptr;
            head_.assign(t, t + k);
            if (k && head_ == kept) { llama_memory_seq_rm(llama_get_memory(ctx), 0, (llama_pos) k, -1); at = (llama_pos) k; first = 1; }
            else { llama_memory_clear(llama_get_memory(ctx), true); kept.clear(); }
        }
        // Everything but the closing text, which goes together with the draft below.
        for (size_t i = first; ok && i + 1 < count; i++) {
            if (newest != a.id) { stale = true; break; }
            ok = mtmd_helper_eval_chunk_single(ear, ctx, mtmd_input_chunks_get(parts, i), at, 0, 1024, false, &at) == 0;
            // Only now is it really there: a request may be broken off before its opening was worked through.
            if (ok && i == 0) kept = head_;
        }
        auto words = [&](const std::string & w, bool special) {
            std::vector<llama_token> t(w.size() + 8);
            int c = llama_tokenize(vocab, w.data(), (int) w.size(), t.data(), (int) t.size(), false, special);
            t.resize(c > 0 ? c : 0); return t;
        };
        // Runs tokens through the model and leaves its choice for what comes after each of them in `choice`.
        std::vector<int> choice; std::vector<double> odds;
        auto run = [&](const std::vector<llama_token> & t, size_t from) {
            choice.assign(t.size(), -1); odds.assign(t.size(), 0);
            llama_batch b = llama_batch_init((int) t.size(), 0, 1); b.n_tokens = (int) t.size();
            for (size_t i = 0; i < t.size(); i++) { b.token[i] = t[i]; b.pos[i] = at + (llama_pos) i; b.n_seq_id[i] = 1; b.seq_id[i][0] = 0; b.logits[i] = i >= from; }
            bool fine = llama_decode(ctx, b) == 0; llama_batch_free(b);
            for (size_t i = from; fine && i < t.size(); i++) {
                const float * lg = llama_get_logits_ith(ctx, (int) i);
                int best = 0; for (int k = 1; k < nv; k++) if (lg[k] > lg[best]) best = k;
                double sum = 0; for (int k = 0; k < nv; k++) sum += std::exp((double) lg[k] - lg[best]);
                choice[i] = best; odds[i] = -std::log(sum);
            }
            at += (llama_pos) t.size(); return fine;
        };
        auto piece = [&](int t) { char b[256]; int k = llama_token_to_piece(vocab, t, b, sizeof b, 0, true); return std::string(b, k > 0 ? k : 0); };
        bool none = false;
        if (ok && !stale && newest != a.id) stale = true;
        if (ok && !stale && count) {
            size_t k = 0; const llama_token * t = mtmd_input_chunk_get_tokens_text(mtmd_input_chunks_get(parts, count - 1), &k);
            std::vector<llama_token> tail(t, t + k), start = words(" Chinese<asr_text>", true), draft = words(a.draft, false), all_ = tail;
            all_.insert(all_.end(), start.begin(), start.end()); all_.insert(all_.end(), draft.begin(), draft.end());
            ok = k > 0 && !start.empty() && run(all_, tail.size() - 1);
            // First the model says which language it hears, or none at all. That is asked, because a model made to write something
            // about silence recites its word list. But whichever language it is, it is told to write Chinese: English stays English
            // that way, while left to itself it now and then translated Chinese commands.
            // It has to be sure: noises, hum and music came out at 0.97 and above, poor recordings of real speech at up to 0.73.
            if (ok) none = piece(choice[tail.size() - 1]).find("None") != std::string::npos && odds[tail.size() - 1] > std::log(0.93);
            // Speech is at most seven or eight syllables a second; anything beyond that is the model repeating itself.
            int most = 24 + (int) (a.sound.size() / 16000.0 * 14);
            size_t i = tail.size() + start.size() - 1, d = 0;   // choice[i] is what comes next; draft[d] is what the draft has there.
            while (ok && !none && !stale && n < most) {
                int best = choice[i];
                sure += odds[i];
                if (llama_vocab_is_eog(vocab, best)) break;
                n++; out += piece(best);
                if (d < draft.size() && draft[d] == best && i + 1 < choice.size()) { i++; d++; continue; }
                // It disagrees. What was run beyond this point is taken back; if its own word turns up a little later in the draft,
                // the rest of the draft is tried again from there.
                llama_pos keep = at - (llama_pos) (choice.size() - 1 - i);
                llama_memory_seq_rm(llama_get_memory(ctx), 0, keep, -1); at = keep;
                size_t e = d; while (e < draft.size() && e < d + 6 && draft[e] != best) e++;
                std::vector<llama_token> next{best};
                if (e < draft.size() && e < d + 6) { d = e + 1; next.insert(next.end(), draft.begin() + (long) d, draft.end()); }
                if (newest != a.id) { stale = true; break; }
                ok = run(next, 0); i = 0;
            }
        }
        mtmd_input_chunks_free(parts); mtmd_bitmap_free(sound);
        if (!ok) { kept.clear(); llama_memory_clear(llama_get_memory(ctx), true); }
        std::string lang = none ? "None" : "Chinese", said = none ? "" : out;
        for (auto * s : {&lang, &said}) for (char & c : *s) if (c == '\n' || c == '\t' || c == '\r') c = ' ';
        int ms = (int) std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t0).count();
        if (stale) said = "-"; else if (!ok) said = "!";
        printf("%u\t%d\t%.3f\t%s\t%s\n", a.id, ms, n ? std::exp(sure / n) : 0.0, lang.c_str(), said.c_str()); fflush(stdout);
    }
    return 0;
}
