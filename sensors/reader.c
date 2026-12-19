#include "exits.skel.h"
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <unistd.h>

static int receive(void *ctx, void *data, size_t len) {
  const struct {
    unsigned pid;
    char comm[16];
  } *event = data;
  if (len != sizeof(*event))
    return 0;
  printf("%u ", event->pid);
  for (size_t i = 0; i < sizeof(event->comm) && event->comm[i]; i++) {
    unsigned char c = event->comm[i];
    putchar(c < 32 || c == 127 ? '?' : c);
  }
  puts("");
  return 0;
}

int main(void) {
  if (prctl(PR_SET_PDEATHSIG, SIGTERM) < 0 || getppid() == 1)
    return 1;
  setvbuf(stdout, NULL, _IOLBF, 0);
  struct exits_bpf *skel = exits_bpf__open();
  if (!skel)
    return 1;
  skel->rodata->owner = getuid();
  int err = exits_bpf__load(skel);
  if (!err)
    err = exits_bpf__attach(skel);
  if (!err) {
    struct ring_buffer *rb =
        ring_buffer__new(bpf_map__fd(skel->maps.exits), receive, NULL, NULL);
    if (!rb)
      err = -1;
    else {
      do {
        err = ring_buffer__poll(rb, -1);
      } while (err >= 0 || err == -EINTR);
      ring_buffer__free(rb);
    }
  }
  exits_bpf__destroy(skel);
  return err != 0;
}
