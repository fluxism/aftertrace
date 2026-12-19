// Optional per-user supplement for processes shorter than the sampling interval.
#include <linux/bpf.h>
#include <bpf/bpf_helpers.h>

const volatile __u32 owner;
struct event {
    __u32 pid;
    char comm[16];
};
struct {
    __uint(type, BPF_MAP_TYPE_RINGBUF);
    __uint(max_entries, 256 * 1024);
} exits SEC(".maps");

// Raw attachment needs no read access to root-only tracefs metadata.
SEC("raw_tp/sched_process_exit")
int on_exit_task(void *ctx) {
    __u64 id = bpf_get_current_pid_tgid();
    if ((__u32)id != id >> 32 || (__u32)bpf_get_current_uid_gid() != owner)
        return 0;
    struct event *item = bpf_ringbuf_reserve(&exits, sizeof(*item), 0);
    if (item) {
        item->pid = id >> 32;
        bpf_get_current_comm(item->comm, sizeof(item->comm));
        bpf_ringbuf_submit(item, 0);
    }
    return 0;
}
char LICENSE[] SEC("license") = "GPL";
