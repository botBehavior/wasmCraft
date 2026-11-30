// Minimal WASI libc backend for this guest. SPDX-License-Identifier: GPL-2.0-or-later
#include <stdint.h>
#include <string.h>
#include <wasi/api.h>

extern unsigned char *wc_read_iwad(size_t *length);
extern _Noreturn void wc_game_exit(unsigned status);

#define WASI(name) __imported_wasi_snapshot_preview1_##name
#define ERR(name) __WASI_ERRNO_##name

static const unsigned char *wad;
static size_t wad_length;
// Doom opens a WAD to inspect it before it opens the actual archive.
enum { ROOT = 3, FIRST_FILE = 4, LAST_FILE = 7 };
static int64_t offset[LAST_FILE - FIRST_FILE + 1] = { -1, -1, -1, -1 };

int wc_iwad_available(void)
{
    if (!wad)
        wad = wc_read_iwad(&wad_length);
    return wad != NULL;
}

static int64_t *position(int fd)
{
    if (fd < FIRST_FILE || fd > LAST_FILE || offset[fd - FIRST_FILE] < 0)
        return NULL;
    return &offset[fd - FIRST_FILE];
}

int WASI(fd_prestat_get)(int fd, __wasi_prestat_t *stat)
{
    if (fd != ROOT)
        return ERR(BADF);
    *stat = (__wasi_prestat_t){ .tag = __WASI_PREOPENTYPE_DIR, .u.dir.pr_name_len = 1 };
    return 0;
}

int WASI(fd_prestat_dir_name)(int fd, char *name, size_t length)
{
    if (fd != ROOT || length != 1)
        return ERR(INVAL);
    *name = '/';
    return 0;
}

int WASI(path_open)(int root, int lookup, const char *path, size_t length, int flags,
                    uint64_t rights, uint64_t inherited, int fdflags, int *out)
{
    (void)lookup; (void)inherited; (void)fdflags;
    if (root != ROOT || flags || (rights & __WASI_RIGHTS_FD_WRITE))
        return ERR(ROFS);
    if (length != 8 || memcmp(path, "doom.wad", 8) != 0)
        return ERR(NOENT);
    if (!wc_iwad_available())
        return ERR(NOENT);
    for (int fd = FIRST_FILE; fd <= LAST_FILE; fd++) {
        if (offset[fd - FIRST_FILE] < 0) {
            offset[fd - FIRST_FILE] = 0;
            *out = fd;
            return 0;
        }
    }
    return ERR(MFILE);
}

int WASI(fd_close)(int fd)
{
    int64_t *cursor = position(fd);
    if (!cursor)
        return ERR(BADF);
    *cursor = -1;
    return 0;
}

int WASI(fd_fdstat_get)(int fd, __wasi_fdstat_t *stat)
{
    if (fd < 0 || (fd > ROOT && !position(fd)))
        return ERR(BADF);
    *stat = (__wasi_fdstat_t){
        .fs_filetype = fd < ROOT ? __WASI_FILETYPE_CHARACTER_DEVICE :
                       fd == ROOT ? __WASI_FILETYPE_DIRECTORY : __WASI_FILETYPE_REGULAR_FILE,
        .fs_rights_base = fd < ROOT ? __WASI_RIGHTS_FD_WRITE :
                          __WASI_RIGHTS_FD_READ | __WASI_RIGHTS_FD_SEEK | __WASI_RIGHTS_FD_TELL,
        .fs_rights_inheriting = fd == ROOT ? UINT64_MAX : 0,
    };
    return 0;
}

int WASI(fd_fdstat_set_flags)(int fd, int flags)
{
    (void)fd; (void)flags;
    return ERR(NOTSUP);
}

int WASI(fd_read)(int fd, const __wasi_iovec_t *vec, size_t count, size_t *read)
{
    int64_t *cursor = position(fd);
    if (!cursor)
        return ERR(BADF);
    *read = 0;
    for (size_t i = 0; i < count && (uint64_t)*cursor < wad_length; i++) {
        size_t remaining = wad_length - (size_t)*cursor;
        size_t size = vec[i].buf_len < remaining ? vec[i].buf_len : remaining;
        memcpy(vec[i].buf, wad + *cursor, size);
        *cursor += size;
        *read += size;
    }
    return 0;
}

int WASI(fd_seek)(int fd, int64_t delta, int whence, uint64_t *out)
{
    int64_t *cursor = position(fd);
    if (!cursor)
        return ERR(BADF);
    int64_t base;
    switch (whence) {
        case __WASI_WHENCE_SET: base = 0; break;
        case __WASI_WHENCE_CUR: base = *cursor; break;
        case __WASI_WHENCE_END: base = (int64_t)wad_length; break;
        default: return ERR(INVAL);
    }
    if (__builtin_add_overflow(base, delta, &base) || base < 0)
        return ERR(INVAL);
    *out = *cursor = base;
    return 0;
}

int WASI(fd_write)(int fd, const __wasi_ciovec_t *vec, size_t count, size_t *written)
{
    if (fd != 1 && fd != 2)
        return ERR(BADF);
    *written = 0;
    for (size_t i = 0; i < count; i++)
        *written += vec[i].buf_len;
    return 0;
}

int WASI(path_create_directory)(int fd, const char *path, size_t len)
{
    (void)fd; (void)path; (void)len;
    return ERR(ROFS);
}

int WASI(path_remove_directory)(int fd, const char *path, size_t len)
{
    return WASI(path_create_directory)(fd, path, len);
}

int WASI(path_unlink_file)(int fd, const char *path, size_t len)
{
    return WASI(path_create_directory)(fd, path, len);
}

int WASI(path_rename)(int fd, const char *path, size_t len, int to_fd, const char *to, size_t to_len)
{
    (void)to_fd; (void)to; (void)to_len;
    return WASI(path_create_directory)(fd, path, len);
}

int WASI(random_get)(void *buffer, size_t length)
{
    (void)buffer; (void)length;
    return ERR(NOSYS);
}

_Noreturn void WASI(proc_exit)(unsigned status) { wc_game_exit(status); }
