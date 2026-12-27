
#include <caml/alloc.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/unixsupport.h>

#include <errno.h>

#ifdef _WIN32
#include <caml/osdeps.h>
#include <caml/threads.h>
#include <windows.h>

#ifndef IO_REPARSE_TAG_AF_UNIX
#define IO_REPARSE_TAG_AF_UNIX 0x80000023
#endif
#endif

CAMLprim value stdune_is_win32_socket(value v_path)
{
#ifdef _WIN32
  CAMLparam1(v_path);
  WIN32_FIND_DATAW data;
  char_os *path = caml_stat_strdup_to_os(String_val(v_path));
  caml_release_runtime_system();
  HANDLE h = FindFirstFileW(path, &data);
  if (h != INVALID_HANDLE_VALUE) FindClose(h);
  caml_acquire_runtime_system();
  caml_stat_free(path);
  CAMLreturn(Val_bool(h != INVALID_HANDLE_VALUE &&
                      (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) &&
                      data.dwReserved0 == IO_REPARSE_TAG_AF_UNIX));
#else
  (void)v_path;
  return Val_false;
#endif
}

#ifndef _WIN32

#include <caml/signals.h>

#include <errno.h>
#include <sys/types.h>
#include <dirent.h>
typedef struct dirent directory_entry;

static int is_dot_or_dot_dot(const char *name)
{
  return name[0] == '.'
    && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'));
}

value val_file_type(int typ) {
  switch(typ)
    {
#ifndef __HAIKU__     
   case DT_REG:
      return Val_int(0);
    case DT_DIR:
      return Val_int(1);
    case DT_CHR:
      return Val_int(2);
    case DT_BLK:
      return Val_int(3);
    case DT_LNK:
      return Val_int(4);
    case DT_FIFO:
      return Val_int(5);
    case DT_SOCK:
      return Val_int(6);
    case DT_UNKNOWN:
      return Val_int(7);
#endif
    default:
      return Val_int(7);
    }
}

CAMLprim value caml__dune_filesystem_stubs__readdir(value vd)
{
  CAMLparam1(vd);
  CAMLlocal2(v_filename, v_tuple);

  DIR * d;
  directory_entry * e;
  d = DIR_Val(vd);
  if (d == (DIR *) NULL) unix_error(EBADF, "readdir", Nothing);
  while (1) {
    caml_enter_blocking_section();
    errno = 0;
    e = readdir((DIR *) d);
    caml_leave_blocking_section();
    if (e == (directory_entry *) NULL) {
      if(errno == 0) {
        CAMLreturn(Val_int(0));
      } else {
        uerror("readdir", Nothing);
      }
    }
    if (!is_dot_or_dot_dot(e->d_name)) break;
  }
  v_filename = caml_copy_string(e->d_name);
  v_tuple = caml_alloc_small(2, 0);
  Field(v_tuple, 0) = v_filename;
#ifndef __HAIKU__
  Field(v_tuple, 1) = val_file_type(e->d_type);
#else
  Field(v_tuple, 1) = Val_int(7);
#endif
  CAMLreturn(v_tuple);
}

#else
CAMLprim value caml__dune_filesystem_stubs__readdir(value vd)
{
  unix_error(ENOSYS, "readdir", Nothing);
}
#endif
