[CCode (cheader_filename = "gbm.h")]
namespace Gbm {
    [CCode (cname = "GBM_BO_USE_RENDERING")] public const uint32 BO_USE_RENDERING;

    [Compact]
    [CCode (cname = "struct gbm_device", free_function = "gbm_device_destroy")]
    public class Device {
        [CCode (cname = "gbm_create_device")] public Device (int fd);
    }

    [Compact]
    [CCode (cname = "struct gbm_bo", free_function = "gbm_bo_destroy")]
    public class BufferObject {
        [CCode (cname = "gbm_bo_get_fd")] public int get_fd ();
        [CCode (cname = "gbm_bo_get_stride")] public uint32 get_stride ();
        [CCode (cname = "gbm_bo_get_offset")] public uint32 get_offset (int plane);
        [CCode (cname = "gbm_bo_get_modifier")] public uint64 get_modifier ();
        [CCode (cname = "gbm_bo_get_plane_count")] public int get_plane_count ();
    }

    [CCode (cname = "gbm_bo_create_with_modifiers2")]
    public BufferObject? create_with_modifiers (Device device, uint32 width, uint32 height, uint32 format,
                                                [CCode (array_length_type = "unsigned int")] uint64[] modifiers, uint32 flags);
}
