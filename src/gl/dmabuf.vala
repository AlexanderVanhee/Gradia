internal class Gd.DmabufAllocator {
    private const uint32 FOURCC_ABGR8888 = 0x34324241;

    private Gbm.Device? device;
    private int device_fd = -1;
    private uint64[] modifiers = {};

    public bool usable {
        get { return device != null && modifiers.length > 0; }
    }

    public DmabufAllocator () {
        var display = EGL.get_current_display ();
        if (display == null || !EGL.has_extension (display, "EGL_EXT_image_dma_buf_import_modifiers"))
            return;
        intptr egl_device;
        if (!EGL.query_display_attrib (display, EGL.DEVICE_EXT, out egl_device))
            return;
        var node = EGL.query_device_string ((void*) egl_device, EGL.DRM_RENDER_NODE_FILE_EXT);
        if (node == null)
            return;
        device_fd = Posix.open (node, Posix.O_RDWR | Posix.O_CLOEXEC);
        if (device_fd < 0)
            return;
        device = new Gbm.Device (device_fd);

        var vulkan = Vk.sampled_modifiers (node);
        var formats = Gdk.Display.get_default ().get_dmabuf_formats ();
        for (size_t i = 0; i < formats.get_n_formats (); i++) {
            uint32 fourcc;
            uint64 modifier;
            formats.get_format (i, out fourcc, out modifier);
            if (fourcc != FOURCC_ABGR8888 || modifier == 0x00ffffffffffffff)
                continue;
            if (vulkan != null && !(modifier in vulkan))
                continue;
            modifiers += modifier;
        }
    }

    public bool allocate (Target target) {
        var bo = Gbm.create_with_modifiers (device, target.width, target.height, FOURCC_ABGR8888, modifiers, Gbm.BO_USE_RENDERING);
        if (bo == null || bo.get_plane_count () != 1)
            return false;

        var fd = bo.get_fd ();
        var stride = bo.get_stride ();
        var offset = bo.get_offset (0);
        var modifier = bo.get_modifier ();
        int[] attribs = {
            EGL.WIDTH, target.width,
            EGL.HEIGHT, target.height,
            EGL.LINUX_DRM_FOURCC_EXT, (int) FOURCC_ABGR8888,
            EGL.DMA_BUF_PLANE0_FD_EXT, fd,
            EGL.DMA_BUF_PLANE0_OFFSET_EXT, (int) offset,
            EGL.DMA_BUF_PLANE0_PITCH_EXT, (int) stride,
            EGL.DMA_BUF_PLANE0_MODIFIER_LO_EXT, (int) (modifier & 0xffffffff),
            EGL.DMA_BUF_PLANE0_MODIFIER_HI_EXT, (int) (modifier >> 32),
            EGL.NONE
        };
        var display = EGL.get_current_display ();
        var image = EGL.create_image (display, null, EGL.LINUX_DMA_BUF_EXT, null, attribs);
        if (image == null) {
            Posix.close (fd);
            return false;
        }
        var attached = target.attach_image (image);
        EGL.destroy_image (display, image);
        if (!attached) {
            Posix.close (fd);
            return false;
        }

        target.fd = fd;
        target.stride = stride;
        target.offset = offset;
        target.modifier = modifier;
        target.fourcc = FOURCC_ABGR8888;
        target.bo = (owned) bo;
        return true;
    }
}
