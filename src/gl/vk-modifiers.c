#include "vk-modifiers.h"
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <vulkan/vulkan.h>

static gboolean
has_extension (VkPhysicalDevice device, const char *name)
{
  uint32_t count = 0;
  vkEnumerateDeviceExtensionProperties (device, NULL, &count, NULL);
  g_autofree VkExtensionProperties *props = g_new (VkExtensionProperties, count);
  vkEnumerateDeviceExtensionProperties (device, NULL, &count, props);
  for (uint32_t i = 0; i < count; i++)
    if (strcmp (props[i].extensionName, name) == 0)
      return TRUE;
  return FALSE;
}

guint64 *
gd_vulkan_sampled_modifiers (const char *render_node, int *n_modifiers)
{
  struct stat st;
  VkInstance instance;
  GArray *result = NULL;

  *n_modifiers = 0;
  if (stat (render_node, &st) != 0)
    return NULL;

  VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1 };
  VkInstanceCreateInfo info = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
  if (vkCreateInstance (&info, NULL, &instance) != VK_SUCCESS)
    return NULL;

  uint32_t n_devices = 0;
  vkEnumeratePhysicalDevices (instance, &n_devices, NULL);
  g_autofree VkPhysicalDevice *devices = g_new (VkPhysicalDevice, n_devices);
  vkEnumeratePhysicalDevices (instance, &n_devices, devices);

  for (uint32_t d = 0; d < n_devices && result == NULL; d++)
    {
      if (!has_extension (devices[d], VK_EXT_PHYSICAL_DEVICE_DRM_EXTENSION_NAME) ||
          !has_extension (devices[d], VK_EXT_IMAGE_DRM_FORMAT_MODIFIER_EXTENSION_NAME))
        continue;

      VkPhysicalDeviceDrmPropertiesEXT drm = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT };
      VkPhysicalDeviceProperties2 props = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &drm };
      vkGetPhysicalDeviceProperties2 (devices[d], &props);
      if (!drm.hasRender || drm.renderMajor != major (st.st_rdev) || drm.renderMinor != minor (st.st_rdev))
        continue;

      VkDrmFormatModifierPropertiesListEXT list = { .sType = VK_STRUCTURE_TYPE_DRM_FORMAT_MODIFIER_PROPERTIES_LIST_EXT };
      VkFormatProperties2 format = { .sType = VK_STRUCTURE_TYPE_FORMAT_PROPERTIES_2, .pNext = &list };
      vkGetPhysicalDeviceFormatProperties2 (devices[d], VK_FORMAT_R8G8B8A8_UNORM, &format);
      g_autofree VkDrmFormatModifierPropertiesEXT *mods = g_new0 (VkDrmFormatModifierPropertiesEXT, list.drmFormatModifierCount);
      list.pDrmFormatModifierProperties = mods;
      vkGetPhysicalDeviceFormatProperties2 (devices[d], VK_FORMAT_R8G8B8A8_UNORM, &format);

      result = g_array_new (FALSE, FALSE, sizeof (guint64));
      for (uint32_t i = 0; i < list.drmFormatModifierCount; i++)
        if (mods[i].drmFormatModifierPlaneCount == 1 &&
            (mods[i].drmFormatModifierTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT))
          g_array_append_val (result, mods[i].drmFormatModifier);
    }

  vkDestroyInstance (instance, NULL);
  if (result == NULL)
    return NULL;
  *n_modifiers = result->len;
  return (guint64 *) g_array_free (result, FALSE);
}
