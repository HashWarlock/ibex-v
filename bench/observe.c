// Linux observer. Keep the much larger Python driver out of peak RSS and timing.
// The child's stdout and stderr are separate from the one trailing metrics line.
#define _GNU_SOURCE
#include <errno.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

static long long ns(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t) < 0) _exit(126);
    return (long long)t.tv_sec * 1000000000 + t.tv_nsec;
}

static long long us(struct timeval t) {
    return (long long)t.tv_sec * 1000000 + t.tv_usec;
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    pid_t child;
    int status;
    struct rusage usage;
    const long long start = ns();
    int rc = posix_spawn(&child, argv[1], NULL, NULL, argv + 1, environ);
    if (rc != 0) { errno = rc; perror(argv[1]); return 126; }
    while (wait4(child, &status, 0, &usage) < 0) {
        if (errno == EINTR) continue;
        perror("wait4");
        return 126;
    }
    const long long elapsed = ns() - start;
    if (!WIFEXITED(status)) return 128 + WTERMSIG(status);
    if (WEXITSTATUS(status)) return WEXITSTATUS(status);
    fprintf(stderr, "\nOBSERVE %lld %lld %ld\n", elapsed,
            us(usage.ru_utime) + us(usage.ru_stime), usage.ru_maxrss);
    return 0;
}
