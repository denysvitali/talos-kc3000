"""Exercise the patched driver's actual match and cache code on a build host."""

import pathlib
import subprocess
import sys
import tempfile

host = pathlib.Path(sys.argv[1]) / "drivers/nvme/host"
core = (host / "core.c").read_text()
header = (host / "nvme.h").read_text()
end = core.index("static void nvme_init_subnqn")
match = core[core.index("struct nvme_core_quirk_entry {"):end]
start = core.index("if ((ns->ctrl->vwc & NVME_CTRL_VWC_PRESENT)")
cache = core[start:core.index("if (info->is_rotational)", start)]
quirks = header[header.index("enum nvme_quirks {"):header.index("static inline char *nvme_quirk_name")]
source = """
#include <assert.h>
#include <stdbool.h>
#include <string.h>
typedef unsigned short u16;
#define le16_to_cpu(v) (v)
#define WARN_ON_ONCE(v) assert(!(v))
#define NVME_CTRL_VWC_PRESENT 1
#define BLK_FEAT_WRITE_CACHE 1
#define BLK_FEAT_FUA 2
struct nvme_id_ctrl {u16 vid; char mn[40], fr[8];};
""" + quirks + match + """
static void check(u16 vid, const char *model, const char *fw, bool affected) {
    struct nvme_id_ctrl id;
    memset(&id, ' ', sizeof(id));
    id.vid = vid;
    memcpy(id.mn, model, strlen(model));
    memcpy(id.fr, fw, strlen(fw));
    struct controller { unsigned long quirks; int vwc; } ctrl = {0};
    for (size_t k = 0; k < sizeof(core_quirks) / sizeof(core_quirks[0]); ++k)
        if (quirk_matches(&id, &core_quirks[k]))
            ctrl.quirks |= core_quirks[k].quirks;
    assert(!!(ctrl.quirks & NVME_QUIRK_NO_FUA) == affected);
    struct {struct controller *ctrl;} n = {&ctrl}, *ns = &n;
    struct {int no_vwc;} i, *info = &i;
    for (ctrl.vwc = 0; ctrl.vwc <= 1; ++ctrl.vwc) {
        for (i.no_vwc = 0; i.no_vwc <= 1; ++i.no_vwc) {
            struct {unsigned features;} lim = {7};
""" + cache + """
            assert(lim.features == (4 | ((ctrl.vwc && !i.no_vwc) ? (affected ? 1 : 3) : 0)));
        }
    }
}
int main(void) {
    check(0x2646, "KINGSTON SKC3000D2048G", "EIFK51.2", true);
    check(0x2646, "KINGSTON SKC3000D2048G", "EIFK31.7", false);
    check(0x2646, "KINGSTON SKC3000D2048G", "EIFK51.3", false);
    check(0x2646, "KINGSTON SKC3000D4096G", "EIFK51.2", false);
    check(0x2646, "KINGSTON SFYRD2000G", "EIFK51.2", false);
    check(0x1234, "KINGSTON SKC3000D2048G", "EIFK51.2", false);
}
"""
with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(["cc", "-x", "c", "-o", tmp + "/test", "-"], input=source, text=True, check=True)
    subprocess.run([tmp + "/test"], check=True)
print("NVMe match and write cache tests passed")
