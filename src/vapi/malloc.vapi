[CCode (cheader_filename = "malloc.h")]
namespace Malloc {
    [CCode (cname = "M_MMAP_THRESHOLD")]
    public const int MMAP_THRESHOLD;
    [CCode (cname = "mallopt")]
    public int set_option (int param, int value);
}
