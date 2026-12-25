/* gdisk-compat.h - lets a1ive's map/wimboot/ntboot modules build against
 * unmodified upstream GRUB. Force-included for every module in this folder.
 * GPLv3+ */
#ifndef GDISK_COMPAT_H
#define GDISK_COMPAT_H 1
/* map/pc carries its own copy of upstream's drivemap handler */
#define grub_drivemap_handler    gdisk_drivemap_handler
#define grub_drivemap_mapstart   gdisk_drivemap_mapstart
#define grub_drivemap_oldhandler gdisk_drivemap_oldhandler
#ifndef ASM_FILE

#include <grub/types.h>
#include <grub/misc.h>
#include <grub/mm.h>
#include <grub/file.h>
#include <grub/disk.h>

/* --- kernel string helpers a1ive exported, upstream does not --- */
char *gdisk_strcat (char *dest, const char *src);
grub_size_t gdisk_strcspn (const char *s, const char *reject);
char *gdisk_strpbrk (const char *s, const char *accept);
int gdisk_sprintf (char *str, const char *fmt, ...);
#define grub_strcat   gdisk_strcat
#define grub_strcspn  gdisk_strcspn
#define grub_strpbrk  gdisk_strpbrk
#define grub_sprintf  gdisk_sprintf

/* --- "mem:ADDR:size:LEN" files --- */
int gdisk_ismemfile (const char *name);
grub_file_t gdisk_file_open (const char *name, enum grub_file_type type);
#define grub_ismemfile  gdisk_ismemfile
#define grub_file_open  gdisk_file_open

/* --- blocklist conversion: optional optimisation, not available upstream --- */
static inline int
grub_blocklist_convert (grub_file_t file __attribute__ ((unused)))
{ return 0; }
static inline grub_ssize_t
grub_blocklist_write (grub_file_t file __attribute__ ((unused)),
                      const char *buf __attribute__ ((unused)),
                      grub_size_t len __attribute__ ((unused)))
{ return -1; }

#define GRUB_DISK_DEVICE_EFIVDISK_ID ((enum grub_disk_dev_id) 0x7664)
#define GRUB_DISK_DEVICE_VFAT_ID     ((enum grub_disk_dev_id) 0x7666)
#define grub_mb_check_bios_int(x) 1

/* private to kern/fs.c upstream */
struct grub_fs_block
{
  grub_disk_addr_t offset;
  grub_disk_addr_t length;
};

/* a1ive kept these IDs in struct grub_partition; read them from disk instead */
grub_err_t gdisk_gpt_guids (grub_disk_t disk, void *disk_guid, void *part_guid);
grub_err_t gdisk_msdos_signature (grub_disk_t disk, void *sig);

#ifdef GRUB_MACHINE_EFI
#include <grub/efi/api.h>
#include <grub/efi/efi.h>
#include <grub/efi/disk.h>

/* upstream renamed the GUID type and calls firmware through typed pointers */
typedef grub_guid_t grub_efi_guid_t;
typedef grub_guid_t grub_gpt_part_guid_t;
#define EFIAPI __grub_efi_api
#define efi_call_0(f)                   (f) ()
#define efi_call_1(f, a)                (f) (a)
#define efi_call_2(f, a, b)             (f) (a, b)
#define efi_call_3(f, a, b, c)          (f) (a, b, c)
#define efi_call_4(f, a, b, c, d)       (f) (a, b, c, d)
#define efi_call_5(f, a, b, c, d, e)    (f) (a, b, c, d, e)
#define efi_call_6(f, a, b, c, d, e, g) (f) (a, b, c, d, e, g)

#define TRUE   ((grub_efi_boolean_t) 1)
#define FALSE  ((grub_efi_boolean_t) 0)
#define EFI_BLOCK_IO_PROTOCOL_REVISION 0x00010000
#define HW_VENDOR_DP         0x04
#define MEDIA_HARDDRIVE_DP   0x01
#define MEDIA_CDROM_DP       0x02
#define MEDIA_DEVICE_PATH    0x04
#define HARDWARE_DEVICE_PATH 0x01
#define GRUB_GPT_HEADER_MAGIC \
  { 0x45, 0x46, 0x49, 0x20, 0x50, 0x41, 0x52, 0x54 }
#ifndef GRUB_GPT_PARTITION_TYPE_EFI_SYSTEM
#define GRUB_GPT_PARTITION_TYPE_EFI_SYSTEM \
  { 0xc12a7328, 0xf81f, 0x11d2, \
    { 0xba, 0x4b, 0x00, 0xa0, 0xc9, 0x3e, 0xc9, 0x3b } }
#endif

#ifndef EFI_REMOVABLE_MEDIA_FILE_NAME
# ifdef __x86_64__
#  define EFI_REMOVABLE_MEDIA_FILE_NAME "/EFI/BOOT/BOOTX64.EFI"
# else
#  define EFI_REMOVABLE_MEDIA_FILE_NAME "/EFI/BOOT/BOOTIA32.EFI"
# endif
#endif
#ifndef CR
# define CR(RECORD, TYPE, FIELD) \
    ((TYPE *) ((char *) (RECORD) - (char *) &(((TYPE *) 0)->FIELD)))
#endif

struct grub_efidisk_data
{
  grub_efi_handle_t handle;
  grub_efi_device_path_t *device_path;
  grub_efi_device_path_t *last_device_path;
  grub_efi_block_io_t *block_io;
  struct grub_efidisk_data *next;
};

struct block_io_protocol
{
  grub_efi_uint64_t revision;
  grub_efi_block_io_media_t *media;
  grub_efi_status_t (EFIAPI *reset) (struct block_io_protocol *this,
                                     grub_efi_boolean_t extended_verification);
  grub_efi_status_t (EFIAPI *read_blocks) (struct block_io_protocol *this,
                                           grub_efi_uint32_t media_id,
                                           grub_efi_lba_t lba,
                                           grub_efi_uintn_t buffer_size,
                                           void *buffer);
  grub_efi_status_t (EFIAPI *write_blocks) (struct block_io_protocol *this,
                                            grub_efi_uint32_t media_id,
                                            grub_efi_lba_t lba,
                                            grub_efi_uintn_t buffer_size,
                                            void *buffer);
  grub_efi_status_t (EFIAPI *flush_blocks) (struct block_io_protocol *this);
};
typedef struct block_io_protocol block_io_protocol_t;

typedef struct
{
  grub_efi_uint64_t addr;
  grub_efi_uint64_t size;
  grub_efi_handle_t handle;
  grub_efi_device_path_t *dp;
  block_io_protocol_t block_io;
  grub_efi_block_io_media_t media;
  grub_file_t file;
} grub_efivdisk_t;

enum grub_efivdisk_type { UNKNOWN, HD, CD, FD, MBR, GPT };

struct grub_efivdisk_data
{
  char devname[20];
  enum grub_efivdisk_type type;
  grub_packed_guid_t guid;
  grub_efivdisk_t vdisk;
  grub_efivdisk_t vpart;
  struct grub_efivdisk_data *next;
};
extern struct grub_efivdisk_data *grub_efivdisk_list;

#define GRUB_EFI_COMPONENT_NAME_PROTOCOL_GUID \
  { 0x107a772c, 0xd5e1, 0x11d4, \
    { 0x9a, 0x46, 0x0, 0x90, 0x27, 0x3f, 0xc1, 0x4d } }
#ifndef GRUB_EFI_COMPONENT_NAME2_PROTOCOL_GUID
#define GRUB_EFI_COMPONENT_NAME2_PROTOCOL_GUID \
  { 0x6a7a5cff, 0xe8d9, 0x4f70, \
    { 0xba, 0xda, 0x75, 0xab, 0x30, 0x25, 0xce, 0x14} }
#endif
struct grub_efi_component_name_protocol
{
  grub_efi_status_t (EFIAPI *get_driver_name)
          (struct grub_efi_component_name_protocol *this,
           grub_efi_char8_t *language, grub_efi_char16_t **driver_name);
  grub_efi_status_t (EFIAPI *get_controller_name)
          (struct grub_efi_component_name_protocol *this,
           grub_efi_handle_t controller_handle, grub_efi_handle_t child_handle,
           grub_efi_char8_t *language, grub_efi_char16_t **controller_name);
  grub_efi_char8_t *supported_languages;
};
typedef struct grub_efi_component_name_protocol grub_efi_component_name_protocol_t;
/* identical layout, only the language code format differs */
typedef struct grub_efi_component_name_protocol grub_efi_component_name2_protocol_t;

grub_efi_device_path_t *
grub_efi_create_device_node (grub_efi_uint8_t type, grub_efi_uintn_t subtype,
                             grub_efi_uint16_t len);
grub_efi_device_path_t *
grub_efi_append_device_node (const grub_efi_device_path_t *path,
                             const grub_efi_device_path_t *node);
char *grub_efi_device_path_to_str (grub_efi_device_path_t *dp);
grub_efi_device_path_t *
grub_efi_file_device_path (grub_efi_device_path_t *dp, const char *filename);
grub_efi_handle_t
grub_efi_bootpart (grub_efi_device_path_t *dp, const char *filename);
grub_efi_handle_t
grub_efi_bootdisk (grub_efi_device_path_t *dp, const char *filename);
#define grub_efi_set_var_attr grub_efi_set_variable_with_attributes
#endif /* GRUB_MACHINE_EFI */

#endif /* !ASM_FILE */
#endif
