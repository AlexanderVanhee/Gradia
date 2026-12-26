[CCode (cheader_filename = "vk-modifiers.h")]
namespace Gd.Vk {
    [CCode (cname = "gd_vulkan_sampled_modifiers", array_length_pos = 1.1, array_length_type = "int")]
    public uint64[]? sampled_modifiers (string render_node);
}
