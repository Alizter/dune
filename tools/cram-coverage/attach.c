#define _GNU_SOURCE
#include <errno.h>
#include <sys/shm.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
extern char dc_start[], dc_stop[];

/* Each process attaches to the same directory. Each cram sandbox gets
   one segment, shared across its subprocesses and restarts. */
static volatile const char config[] = "DCMAP:XXXXXXXXXX:XXXXXXXXXXXXXXXX";
enum { slots = 8192 };
struct slot { uint64_t prefix; char key[32]; int id; uint32_t starts; };
struct directory { uint64_t cookie, errors; struct slot data[slots]; };
_Static_assert(sizeof(struct slot) == 48, "slot layout");
static void fail(struct directory *dir) {
  if (dir) __atomic_add_fetch(&dir->errors, 1, __ATOMIC_RELAXED);
  fputs("DUNE-COVERAGE: attachment failed\n", stderr);
  _exit(125);
}

static const char *digest(const char *s) {
  if (!s) return NULL;
  const char *p = strstr(s, "/.sandbox/");
  if (!p) return NULL;
  p += strlen("/.sandbox/");
  return strspn(p, "0123456789abcdef") == 32 && p[32] == '/' ? p : NULL;
}

__attribute__((constructor)) static void attach_hits(void) {
  int saved_errno = errno;
  char local[sizeof config];
  for (unsigned i = 0; i < sizeof config; i++) local[i] = config[i];
  if (local[6] == 'X') return;
  int id = (int)strtol(local + 6, NULL, 10);
  uint64_t cookie = strtoull(local + 17, NULL, 16);
  struct directory *dir = shmat(id, NULL, 0);
  if (dir == (void *)-1 || dir->cookie != cookie) fail(NULL);
  const char *key = digest(getenv("BUILD_PATH_PREFIX_MAP"));
  char cwd[4096];
  if (!key) key = digest(getcwd(cwd, sizeof cwd));
  if (!key) key = "--------------------------------";
  uint64_t prefix;
  memcpy(&prefix, key, sizeof prefix);
  unsigned h = 0;
  for (unsigned i = 0; i < 32; ++i) h = h * 31 + key[i];
  for (unsigned i = 0; i < slots; ++i) {
    struct slot *s = &dir->data[(h + i) % slots];
    uint64_t empty = 0;
    int segment;
    if (__atomic_compare_exchange_n(&s->prefix, &empty, prefix, 0,
                                    __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
      memcpy(s->key, key, 32);
      segment = shmget(IPC_PRIVATE, (uintptr_t)dc_stop - (uintptr_t)dc_start,
                       IPC_CREAT | 0600);
      __atomic_store_n(&s->id, segment + 1, __ATOMIC_RELEASE);
      if (segment < 0) fail(dir);
    } else {
      if (empty != prefix) continue;
      int ready = 0;
      for (int j = 0; j < 1000; j++) {
        ready = __atomic_load_n(&s->id, __ATOMIC_ACQUIRE);
        if (ready) break;
        usleep(100);
      }
      if (!ready) fail(dir);
      if (memcmp(s->key, key, 32)) continue;
      segment = ready - 1;
    }
    if (shmat(segment, dc_start, SHM_REMAP) != dc_start) fail(dir);
    __atomic_add_fetch(&s->starts, 1, __ATOMIC_RELAXED);
    shmdt(dir);
    errno = saved_errno;
    return;
  }
  fail(dir);
}
