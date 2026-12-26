/* What Microsoft's static libraries would add to a game's library, for games built on Linux. Blood can't
   say any of this itself. See docs/decisions/0010-windows-from-linux.md. */
#include <stdarg.h>
#include <stddef.h>

int __stdio_common_vsprintf(unsigned long long, char *, size_t, const char *, void *, va_list);
int __stdio_common_vfprintf(unsigned long long, void *, const char *, void *, va_list);
void *__acrt_iob_func(unsigned);

/* The compiler asks for this in code that uses floating point numbers. */
int _fltused = 0;

/* Windows calls this when it loads the library. There is nothing to prepare. */
int _DllMainCRTStartup(void *library, unsigned reason, void *reserved) {
    (void)library, (void)reason, (void)reserved;
    return 1;
}

/* Tells Windows where the thread-local values are, so that every thread gets its own. */
unsigned _tls_index = 0;
__attribute__((section(".tls"))) char _tls_start = 0;
__attribute__((section(".tls$ZZZ"))) char _tls_end = 0;
typedef void (*callback)(void *, unsigned, void *);
__attribute__((section(".CRT$XLA"))) callback __xl_a = 0;
__attribute__((section(".CRT$XLZ"))) callback __xl_z = 0;
__attribute__((section(".rdata$T"))) const struct {
    void *start, *end, *index, *callbacks;
    unsigned zero, flags;
} _tls_used = {&_tls_start, &_tls_end, &_tls_index, &__xl_a + 1, 0, 0};

/* Windows only has the general form of these two. */
int snprintf(char *to, size_t room, const char *format, ...) {
    va_list list;
    va_start(list, format);
    /* 2: always end the text, and return the length it would have had, like standard C. */
    int length = __stdio_common_vsprintf(2, to, room, format, 0, list);
    va_end(list);
    return length < 0 ? -1 : length;
}

int printf(const char *format, ...) {
    va_list list;
    va_start(list, format);
    int length = __stdio_common_vfprintf(0, __acrt_iob_func(1), format, 0, list);
    va_end(list);
    return length;
}
