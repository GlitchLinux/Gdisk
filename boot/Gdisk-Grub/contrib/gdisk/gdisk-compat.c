/* gdisk-compat.c - helpers a1ive's fork had in its GRUB kernel. Linked into
 * map.mod; wimboot.mod and ntboot.mod pick them up from there.
 * Based on GRUB and a1ive/grub, GPLv3+ */
#include <grub/types.h>
#include <grub/misc.h>
#include <grub/mm.h>
#include <grub/err.h>
#include <grub/fs.h>
#include <grub/file.h>
#include <grub/charset.h>
#include <grub/uuid.h>
#include <grub/partition.h>
#include <grub/gpt_partition.h>
#undef grub_file_open

char *
gdisk_strcat (char *dest, const char *src)
{
  grub_strcpy (dest + grub_strlen (dest), src);
  return dest;
}

grub_size_t
gdisk_strcspn (const char *s, const char *reject)
{
  grub_size_t n = 0;
  while (s[n] && ! grub_strchr (reject, s[n]))
    n++;
  return n;
}

char *
gdisk_strpbrk (const char *s, const char *accept)
{
  s += gdisk_strcspn (s, accept);
  return *s ? (char *) s : NULL;
}

int
gdisk_sprintf (char *str, const char *fmt, ...)
{
  va_list ap;
  int ret;
  va_start (ap, fmt);
  ret = grub_vsnprintf (str, 0x7fffffff, fmt, ap);
  va_end (ap);
  return ret;
}

static grub_uint32_t rnd = 1;

grub_uint32_t
grub_rand (void)
{
  rnd = rnd * 1103515245 + 12345;
  return (rnd << 16) | ((rnd >> 16) & 0xFFFF);
}

void
grub_srand (grub_uint32_t seed)
{
  rnd = seed;
}

grub_err_t
gdisk_gpt_guids (grub_disk_t disk, void *disk_guid, void *part_guid)
{
  struct grub_gpt_header hdr;
  struct grub_gpt_partentry entry;
  grub_partition_t p = disk->partition;

  disk->partition = p->parent;
  /* the header is in logical sector 1 */
  if (grub_disk_read (disk, 1ULL << (disk->log_sector_size - GRUB_DISK_SECTOR_BITS),
		      0, sizeof (hdr), &hdr) == GRUB_ERR_NONE
      && grub_disk_read (disk, p->offset, p->index, sizeof (entry), &entry)
	 == GRUB_ERR_NONE)
    {
      grub_memcpy (disk_guid, &hdr.guid, 16);
      grub_memcpy (part_guid, &entry.guid, 16);
    }
  disk->partition = p;
  return grub_errno;
}

grub_err_t
gdisk_msdos_signature (grub_disk_t disk, void *sig)
{
  grub_partition_t p = disk->partition;

  disk->partition = 0;
  grub_disk_read (disk, 0, 0x1b8, 4, sig);
  disk->partition = p;
  return grub_errno;
}

/* mem:ADDR:size:LEN pseudo files */
static grub_ssize_t
memfs_read (grub_file_t file, char *buf, grub_size_t len)
{
  if (buf)
    grub_memcpy (buf, (grub_uint8_t *) file->data + file->offset, len);
  return len;
}

static struct grub_fs gdisk_memfs = { .name = "gdiskmem", .fs_read = memfs_read };

int
gdisk_ismemfile (const char *name)
{
  return name && grub_strncmp (name, "mem:", 4) == 0
	 && grub_strstr (name, ":size:");
}

grub_file_t
gdisk_file_open (const char *name, enum grub_file_type type)
{
  grub_file_t file;

  if (! gdisk_ismemfile (name))
    return grub_file_open (name, type);
  file = grub_zalloc (sizeof (*file));
  if (! file)
    return 0;
  file->name = grub_strdup (name);
  file->fs = &gdisk_memfs;
  file->data = (void *) (grub_addr_t) grub_strtoull (name + 4, 0, 0);
  file->size = grub_strtoull (grub_strstr (name, ":size:") + 6, 0, 0);
  grub_errno = GRUB_ERR_NONE;
  return file;
}

#ifdef GRUB_MACHINE_EFI
struct grub_efivdisk_data *grub_efivdisk_list;

static void
dp_end (grub_efi_device_path_t *d)
{
  d->type = GRUB_EFI_END_DEVICE_PATH_TYPE;
  d->subtype = GRUB_EFI_END_ENTIRE_DEVICE_PATH_SUBTYPE;
  d->length = sizeof (*d);
}

/* bytes before the end node */
static grub_size_t
dp_len (const grub_efi_device_path_t *dp)
{
  const grub_efi_device_path_t *d = dp;
  while (d && GRUB_EFI_DEVICE_PATH_VALID (d) && ! GRUB_EFI_END_ENTIRE_DEVICE_PATH (d))
    d = GRUB_EFI_NEXT_DEVICE_PATH (d);
  return (const char *) d - (const char *) dp;
}

grub_efi_device_path_t *
grub_efi_create_device_node (grub_efi_uint8_t type, grub_efi_uintn_t subtype,
			     grub_efi_uint16_t len)
{
  grub_efi_device_path_t *dp;
  if (len < sizeof (*dp))
    return NULL;
  dp = grub_zalloc (len);
  if (dp)
    {
      dp->type = type;
      dp->subtype = subtype;
      dp->length = len;
    }
  return dp;
}

grub_efi_device_path_t *
grub_efi_append_device_node (const grub_efi_device_path_t *path,
			     const grub_efi_device_path_t *node)
{
  grub_size_t plen = path ? dp_len (path) : 0;
  grub_size_t nlen = node ? node->length : 0;
  char *p = grub_malloc (plen + nlen + sizeof (grub_efi_device_path_t));
  if (! p)
    return NULL;
  if (plen)
    grub_memcpy (p, path, plen);
  if (nlen)
    grub_memcpy (p + plen, node, nlen);
  dp_end ((grub_efi_device_path_t *) (void *) (p + plen + nlen));
  return (grub_efi_device_path_t *) (void *) p;
}

/* only used for messages */
char *
grub_efi_device_path_to_str (grub_efi_device_path_t *dp)
{
  char *s = grub_strdup (""), *n;
  while (s && dp && GRUB_EFI_DEVICE_PATH_VALID (dp)
	 && ! GRUB_EFI_END_ENTIRE_DEVICE_PATH (dp))
    {
      n = grub_xasprintf ("%s/%x.%x", s, dp->type, dp->subtype);
      grub_free (s);
      s = n;
      dp = GRUB_EFI_NEXT_DEVICE_PATH (dp);
    }
  return s;
}

grub_efi_device_path_t *
grub_efi_file_device_path (grub_efi_device_path_t *dp, const char *filename)
{
  grub_size_t len = grub_strlen (filename), n, i;
  grub_efi_file_path_device_path_t *fp;
  grub_efi_device_path_t *ret;

  fp = grub_zalloc (sizeof (*fp) + (len + 1) * 2 * sizeof (grub_efi_char16_t));
  if (! fp)
    return NULL;
  n = grub_utf8_to_utf16 (fp->path_name, len * 2,
			  (const grub_uint8_t *) filename, len, 0);
  for (i = 0; i < n; i++)
    if (fp->path_name[i] == '/')
      fp->path_name[i] = '\\';
  fp->path_name[n++] = 0;
  fp->header.type = GRUB_EFI_MEDIA_DEVICE_PATH_TYPE;
  fp->header.subtype = GRUB_EFI_FILE_PATH_DEVICE_PATH_SUBTYPE;
  fp->header.length = sizeof (*fp) + n * sizeof (grub_efi_char16_t);
  ret = grub_efi_append_device_node (dp, &fp->header);
  grub_free (fp);
  return ret;
}

grub_efi_handle_t
grub_efi_bootpart (grub_efi_device_path_t *dp, const char *filename)
{
  grub_efi_handle_t image = NULL;
  grub_efi_boot_services_t *b = grub_efi_system_table->boot_services;
  grub_efi_device_path_t *file = dp ? grub_efi_file_device_path (dp, filename) : NULL;

  if (! file)
    return NULL;
  if (b->load_image (1, grub_efi_image_handle, file, NULL, 0, &image)
      != GRUB_EFI_SUCCESS)
    image = NULL;
  grub_printf ("%s %s\n", image ? "Will boot" : "Not bootable:", filename);
  grub_free (file);
  return image;
}

grub_efi_handle_t
grub_efi_bootdisk (grub_efi_device_path_t *dp, const char *filename)
{
  static grub_guid_t sfs = GRUB_EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID;
  grub_efi_boot_services_t *b = grub_efi_system_table->boot_services;
  grub_efi_uintn_t count = 0, i;
  grub_efi_handle_t *buf = NULL, image = NULL;
  grub_size_t plen = dp ? dp_len (dp) : 0;

  if (! plen || b->locate_handle_buffer (GRUB_EFI_BY_PROTOCOL, &sfs, NULL,
					 &count, &buf) != GRUB_EFI_SUCCESS)
    return NULL;
  for (i = 0; i < count && ! image; i++)
    {
      grub_efi_device_path_t *c = grub_efi_get_device_path (buf[i]);
      /* child = starts with the parent path and has more nodes */
      if (c && dp_len (c) > plen && grub_memcmp (c, dp, plen) == 0)
	image = grub_efi_bootpart (c, filename);
    }
  b->free_pool (buf);
  return image;
}
#endif
