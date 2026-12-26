[CCode (cheader_filename = "epoxy/egl.h")]
namespace EGL {
    [CCode (cname = "EGL_LINUX_DMA_BUF_EXT")] public const uint LINUX_DMA_BUF_EXT;
    [CCode (cname = "EGL_DEVICE_EXT")] public const int DEVICE_EXT;
    [CCode (cname = "0x3377")] public const int DRM_RENDER_NODE_FILE_EXT;
    [CCode (cname = "EGL_WIDTH")] public const int WIDTH;
    [CCode (cname = "EGL_HEIGHT")] public const int HEIGHT;
    [CCode (cname = "EGL_LINUX_DRM_FOURCC_EXT")] public const int LINUX_DRM_FOURCC_EXT;
    [CCode (cname = "EGL_DMA_BUF_PLANE0_FD_EXT")] public const int DMA_BUF_PLANE0_FD_EXT;
    [CCode (cname = "EGL_DMA_BUF_PLANE0_OFFSET_EXT")] public const int DMA_BUF_PLANE0_OFFSET_EXT;
    [CCode (cname = "EGL_DMA_BUF_PLANE0_PITCH_EXT")] public const int DMA_BUF_PLANE0_PITCH_EXT;
    [CCode (cname = "EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT")] public const int DMA_BUF_PLANE0_MODIFIER_LO_EXT;
    [CCode (cname = "EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT")] public const int DMA_BUF_PLANE0_MODIFIER_HI_EXT;
    [CCode (cname = "EGL_NONE")] public const int NONE;

    [CCode (cname = "epoxy_has_egl_extension")] public bool has_extension (void* display, string name);
    [CCode (cname = "eglGetCurrentDisplay")] public void* get_current_display ();
    [CCode (cname = "eglCreateImageKHR")] public void* create_image (void* display, void* context, uint target, void* buffer, [CCode (array_length = false)] int[] attribs);
    [CCode (cname = "eglDestroyImageKHR")] public bool destroy_image (void* display, void* image);
    [CCode (cname = "eglQueryDisplayAttribEXT")] public bool query_display_attrib (void* display, int attribute, out intptr value);
    [CCode (cname = "eglQueryDeviceStringEXT")] public unowned string? query_device_string (void* device, int name);
    [CCode (cname = "glEGLImageTargetTexture2DOES")] public void image_target_texture_2d (uint target, void* image);
}
