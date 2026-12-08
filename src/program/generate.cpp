// src/program/generate.cpp - the generate driver: it composes the components into a token.
//
//     embed_row(token)  ->  48 captured layer graphs (the CPU expert pool behind the doorbell)  ->
//     lm_head(R)        ->  sample        ->  embed_row(next)  ->  ...
//
// There is no tokenizer here: the prompt arrives as ids via `--tokens`, so a logit comparison against a reference runs
// on the same ids on both sides.

#include "generate/run.hpp"
#if defined(_WIN32)
#include "basalt/platform/win.hpp"
#include <cstdlib>
#endif

int main(int argc, char** argv) {
#if defined(_WIN32)
    if (std::getenv("BASALT_NO_HIGH_PRIO") == nullptr)
        (void) SetPriorityClass(GetCurrentProcess(), HIGH_PRIORITY_CLASS);
    // Raise Windows timer resolution from 15.6 ms to 1 ms to cut WDDM/wakeup jitter across 40 layers/window.
    struct WinTimerGuard {
        using Fn = unsigned int(__stdcall*)(unsigned int);
        HMODULE mod = nullptr;
        Fn end_fn = nullptr;
        WinTimerGuard() {
            if (std::getenv("BASALT_NO_WIN_TIMER") != nullptr) return;
            mod = LoadLibraryA("winmm.dll");
            if (!mod) return;
            auto beg = reinterpret_cast<Fn>(GetProcAddress(mod, "timeBeginPeriod"));
            end_fn = reinterpret_cast<Fn>(GetProcAddress(mod, "timeEndPeriod"));
            if (beg) (void) beg(1);
        }
        ~WinTimerGuard() {
            if (end_fn) (void) end_fn(1);
            if (mod) FreeLibrary(mod);
        }
    } win_timer_guard;
#endif
    return basalt::program::generate::run(argc, argv);
}
