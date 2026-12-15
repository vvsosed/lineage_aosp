/*
 * tm1709-rootfiles: Android's own directories ("/") for the Files app.
 *
 *     tm1709-rootfiles MOUNT_POINT          (the init file gives /mnt/media_rw/android)
 *
 * An app cannot read most of "/": the files belong to other users and, more to the point,
 * carry SELinux labels that no app may touch. This program runs as root in the su domain
 * (userdebug and eng builds only, like the boot log service) and shows "/" once more as a
 * FUSE file system. Whatever is asked of a file there, this program does to the real file.
 * The mount has one label for everything (fuse, the label of shared storage), so the
 * Files app's storage provider can work in it; patches/frameworks/base/0006 adds it to
 * that provider as the storage "Android system".
 *
 * Who may use it. Every request names the user id of the process that made it. Requests
 * that name a path are served only for root and for the storage provider
 * (com.android.externalstorage, read from /data/system/packages.list). The mount point is
 * below /mnt/media_rw, which is open to every app with "All files access"; without this
 * check each of them would have root's files. Reading and writing a file that is already
 * open is not checked: the provider opens a file and hands it to the app that shows it.
 *
 * What it shows, and what not:
 *   - directories and ordinary files. Symbolic links are left out: the provider follows
 *     a link and works on what it points to, so deleting the entry "sdcard" would empty
 *     the shared storage. Sockets, pipes and device files are left out as well.
 *   - not /proc, /sys and /dev (no files in the usual sense, and writing there acts on
 *     the kernel and on devices), and not this mount itself.
 *   - not the places where the same files show a second time: /storage, /data_mirror and
 *     in /mnt the directories media_rw, user, pass_through, runtime, androidwritable and
 *     installer. They are the shared storage, the apps' data and the disks that vold
 *     mounts (the hard disk, USB sticks), all of which Files lists by themselves or shows
 *     below "data". Deleting "mnt" here would otherwise empty the hard disk.
 *   - a directory at the top ("data", "system", ...) and any directory that a file system
 *     is mounted on stays: it cannot be removed or renamed. The kernel would refuse both
 *     anyway, but Files empties a directory before it removes it, and it takes "can be
 *     written" for "can be deleted, renamed and filled": so the answer to that question
 *     is no for these directories, and a new file cannot be made directly in them from
 *     Files (it can one level down). What is below them is as open as root finds it:
 *     deleting "data/app" from Files is final.
 *   - /metadata and /mnt/vendor/persist can be read and not changed. The first holds the
 *     keys of /data (without them every file of the user is lost), the second the boot
 *     loader's record of which slot starts (without it the notebook may not start).
 *   - /system, /vendor, /product and the other parts of the image are mounted read-only
 *     by the kernel; a write there fails as it would for root in a shell.
 *
 * A new file or directory gets the owner, the group and the SELinux label of the directory
 * it is made in, so that whoever owns that directory can use it.
 *
 * Built on libfuse's path interface (external/libfuse); the model is its example
 * passthrough.c, which this tree does not carry.
 */
#define FUSE_USE_VERSION 317

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <fuse.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#include <mutex>
#include <string>

namespace {

constexpr const char* kProvider = "com.android.externalstorage";
constexpr const char* kPackageList = "/data/system/packages.list";
constexpr uid_t kPerUserRange = 100000;  // AID_USER_OFFSET
constexpr const char* kLeftOut[] = {
        "/proc", "/sys", "/dev",
        // the same files a second time (the comment at the top explains)
        "/storage", "/data_mirror", "/mnt/media_rw", "/mnt/user", "/mnt/pass_through",
        "/mnt/runtime", "/mnt/androidwritable", "/mnt/installer"};
constexpr const char* kReadOnly[] = {"/metadata", "/mnt/vendor/persist"};

std::string gMountPoint;
std::mutex gLock;
uid_t gProviderAppId = 0;
time_t gProviderLoaded = 0;
uid_t gLastRefused = 0;

// The kernel log, where the device's other small services write.
void say(const char* format, ...) {
    char text[256];
    int n = snprintf(text, sizeof(text), "<6>tm1709-rootfiles: ");
    va_list args;
    va_start(args, format);
    vsnprintf(text + n, sizeof(text) - n, format, args);
    va_end(args);
    int fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    if (fd >= 0) {
        (void)!write(fd, text, strlen(text));
        close(fd);
    }
}

bool isOrBelow(const char* path, const char* dir) {
    size_t n = strlen(dir);
    return strncmp(path, dir, n) == 0 && (path[n] == '\0' || path[n] == '/');
}

bool leftOut(const char* path) {
    for (const char* dir : kLeftOut) {
        if (isOrBelow(path, dir)) return true;
    }
    return isOrBelow(path, gMountPoint.c_str());
}

bool readOnly(const char* path) {
    for (const char* dir : kReadOnly) {
        if (isOrBelow(path, dir)) return true;
    }
    return false;
}

// A directory or file at the top, or a directory that a file system is mounted on.
bool staysInPlace(const char* path) {
    const char* slash = strrchr(path, '/');
    if (slash == nullptr || slash == path) return true;
    std::string above(path, slash - path);
    struct stat here, parent;
    if (lstat(path, &here) != 0 || lstat(above.c_str(), &parent) != 0) return false;
    return S_ISDIR(here.st_mode) && here.st_dev != parent.st_dev;
}

bool shownType(mode_t mode) {
    return S_ISDIR(mode) || S_ISREG(mode);
}

time_t monotonicSeconds() {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec;
}

// Needs gLock.
void loadProvider() {
    gProviderLoaded = monotonicSeconds();
    FILE* list = fopen(kPackageList, "re");
    if (list == nullptr) return;
    char line[1024];
    while (fgets(line, sizeof(line), list) != nullptr) {
        char name[256];
        unsigned int uid;
        if (sscanf(line, "%255s %u", name, &uid) == 2 && strcmp(name, kProvider) == 0) {
            gProviderAppId = uid % kPerUserRange;
            break;
        }
    }
    fclose(list);
}

bool callerAllowed() {
    uid_t uid = fuse_get_context()->uid;
    if (uid == 0) return true;
    uid_t appId = uid % kPerUserRange;
    std::lock_guard<std::mutex> lock(gLock);
    if (gProviderAppId == 0 && monotonicSeconds() - gProviderLoaded >= 5) loadProvider();
    if (gProviderAppId != 0 && appId == gProviderAppId) return true;
    if (uid != gLastRefused) {
        gLastRefused = uid;
        say("refused user id %u (served: root and %s, app id %u)\n", uid, kProvider,
            gProviderAppId);
    }
    return false;
}

// What every request that names a path starts with. Returns 0 or the error to answer.
int enter(const char* path, bool changes = false) {
    if (!callerAllowed()) return -EACCES;
    if (leftOut(path)) return -ENOENT;
    if (changes && readOnly(path)) return -EROFS;
    return 0;
}

int result(int rc) {
    return rc == 0 ? 0 : -errno;
}

// Owner, group and SELinux label of the directory a new file or directory was made in.
// Best effort: a FAT or NTFS volume has neither.
void takeAfterParent(const char* path) {
    std::string parent(path);
    size_t slash = parent.rfind('/');
    parent = slash == 0 ? "/" : parent.substr(0, slash);
    struct stat st;
    if (lstat(parent.c_str(), &st) == 0) {
        (void)!lchown(path, st.st_uid, st.st_gid);
    }
    char label[256];
    ssize_t n = lgetxattr(parent.c_str(), "security.selinux", label, sizeof(label));
    if (n > 0) {
        (void)!lsetxattr(path, "security.selinux", label, n, 0);
    }
}

int fsGetattr(const char* path, struct stat* st, struct fuse_file_info* fi) {
    if (fi != nullptr) return result(fstat(static_cast<int>(fi->fh), st));
    if (int rc = enter(path)) return rc;
    if (lstat(path, st) != 0) return -errno;
    return shownType(st->st_mode) ? 0 : -ENOENT;
}

int fsAccess(const char* path, int mask) {
    if (int rc = enter(path, (mask & W_OK) != 0)) return rc;
    if ((mask & W_OK) != 0 && staysInPlace(path)) return -EACCES;
    return result(access(path, mask));
}

int fsOpendir(const char* path, struct fuse_file_info* fi) {
    if (int rc = enter(path)) return rc;
    DIR* dir = opendir(path);
    if (dir == nullptr) return -errno;
    fi->fh = reinterpret_cast<uintptr_t>(dir);
    return 0;
}

int fsReaddir(const char* path, void* buffer, fuse_fill_dir_t fill, off_t /*offset*/,
              struct fuse_file_info* fi, enum fuse_readdir_flags /*flags*/) {
    DIR* dir = reinterpret_cast<DIR*>(static_cast<uintptr_t>(fi->fh));
    rewinddir(dir);
    std::string base = strcmp(path, "/") == 0 ? "" : path;
    while (struct dirent* entry = readdir(dir)) {
        const char* name = entry->d_name;
        bool dots = strcmp(name, ".") == 0 || strcmp(name, "..") == 0;
        if (!dots && leftOut((base + "/" + name).c_str())) continue;
        // Every entry goes out with all of its attributes. When the kernel asks for a
        // listing with attributes (it does so by itself), this tree's libfuse sends what
        // it is given here as the whole truth about the file, whatever the flag says: with
        // the type alone every file had the size 0 and no date for the next second.
        struct stat st;
        if (fstatat(dirfd(dir), name, &st, AT_SYMLINK_NOFOLLOW) != 0) continue;
        if (!shownType(st.st_mode)) continue;
        if (fill(buffer, name, &st, 0, FUSE_FILL_DIR_PLUS) != 0) break;
    }
    return 0;
}

int fsReleasedir(const char* /*path*/, struct fuse_file_info* fi) {
    closedir(reinterpret_cast<DIR*>(static_cast<uintptr_t>(fi->fh)));
    return 0;
}

int fsMkdir(const char* path, mode_t mode) {
    if (int rc = enter(path, true)) return rc;
    if (mkdir(path, mode) != 0) return -errno;
    takeAfterParent(path);
    return 0;
}

int fsMknod(const char* path, mode_t mode, dev_t /*device*/) {
    if (int rc = enter(path, true)) return rc;
    if (!S_ISREG(mode)) return -EPERM;
    int fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, mode & 07777);
    if (fd < 0) return -errno;
    close(fd);
    takeAfterParent(path);
    return 0;
}

int fsUnlink(const char* path) {
    if (int rc = enter(path, true)) return rc;
    if (staysInPlace(path)) return -EBUSY;
    return result(unlink(path));
}

int fsRmdir(const char* path) {
    if (int rc = enter(path, true)) return rc;
    if (staysInPlace(path)) return -EBUSY;
    return result(rmdir(path));
}

int fsRename(const char* from, const char* to, unsigned int flags) {
    if (int rc = enter(from, true)) return rc;
    if (int rc = enter(to, true)) return rc;
    if (staysInPlace(from) || staysInPlace(to)) return -EBUSY;
    return result(static_cast<int>(syscall(SYS_renameat2, AT_FDCWD, from, AT_FDCWD, to, flags)));
}

int fsChmod(const char* path, mode_t mode, struct fuse_file_info* /*fi*/) {
    if (int rc = enter(path, true)) return rc;
    return result(chmod(path, mode));
}

int fsChown(const char* path, uid_t uid, gid_t gid, struct fuse_file_info* /*fi*/) {
    if (int rc = enter(path, true)) return rc;
    return result(lchown(path, uid, gid));
}

int fsTruncate(const char* path, off_t size, struct fuse_file_info* fi) {
    if (fi != nullptr) return result(ftruncate(static_cast<int>(fi->fh), size));
    if (int rc = enter(path, true)) return rc;
    return result(truncate(path, size));
}

int fsUtimens(const char* path, const struct timespec times[2], struct fuse_file_info* /*fi*/) {
    if (int rc = enter(path, true)) return rc;
    return result(utimensat(AT_FDCWD, path, times, AT_SYMLINK_NOFOLLOW));
}

int openFlags(const struct fuse_file_info* fi) {
    // O_DIRECT would need aligned buffers, which a FUSE request does not promise.
    return (fi->flags & ~O_DIRECT) | O_NOFOLLOW | O_CLOEXEC;
}

int fsOpen(const char* path, struct fuse_file_info* fi) {
    bool writes = (fi->flags & O_ACCMODE) != O_RDONLY || (fi->flags & O_TRUNC) != 0;
    if (int rc = enter(path, writes)) return rc;
    int fd = open(path, openFlags(fi) & ~(O_CREAT | O_EXCL));
    if (fd < 0) return -errno;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) {
        close(fd);
        return -EACCES;
    }
    fi->fh = fd;
    return 0;
}

int fsCreate(const char* path, mode_t mode, struct fuse_file_info* fi) {
    if (int rc = enter(path, true)) return rc;
    int fd = open(path, openFlags(fi) | O_CREAT | O_EXCL, mode & 07777);
    if (fd >= 0) {
        takeAfterParent(path);
    } else if (errno == EEXIST && (fi->flags & O_EXCL) == 0) {
        // Made by someone else since the kernel looked: an ordinary open, and no new owner.
        fd = open(path, openFlags(fi) & ~(O_CREAT | O_EXCL));
    }
    if (fd < 0) return -errno;
    fi->fh = fd;
    return 0;
}

int fsRead(const char* /*path*/, char* buffer, size_t size, off_t offset,
           struct fuse_file_info* fi) {
    ssize_t n = pread(static_cast<int>(fi->fh), buffer, size, offset);
    return n < 0 ? -errno : static_cast<int>(n);
}

int fsWrite(const char* /*path*/, const char* buffer, size_t size, off_t offset,
            struct fuse_file_info* fi) {
    ssize_t n = pwrite(static_cast<int>(fi->fh), buffer, size, offset);
    return n < 0 ? -errno : static_cast<int>(n);
}

int fsStatfs(const char* path, struct statvfs* st) {
    if (int rc = enter(path)) return rc;
    return result(statvfs(path, st));
}

int fsFlush(const char* /*path*/, struct fuse_file_info* fi) {
    // Called at every close of a descriptor of the file; what close() would report.
    int copy = dup(static_cast<int>(fi->fh));
    if (copy < 0) return -errno;
    return result(close(copy));
}

int fsRelease(const char* /*path*/, struct fuse_file_info* fi) {
    close(static_cast<int>(fi->fh));
    return 0;
}

int fsFsync(const char* /*path*/, int dataOnly, struct fuse_file_info* fi) {
    int fd = static_cast<int>(fi->fh);
    return result(dataOnly ? fdatasync(fd) : fsync(fd));
}

}  // namespace

int main(int argc, char** argv) {
    if (argc != 2 || argv[1][0] != '/') {
        fprintf(stderr, "usage: %s MOUNT_POINT\n", argv[0]);
        return 2;
    }
    gMountPoint = argv[1];
    while (gMountPoint.size() > 1 && gMountPoint.back() == '/') gMountPoint.pop_back();

    // vold ends every FUSE connection when it starts over (once in every boot, when boot
    // completes; VolumeManager::reset). This program then ends, init starts it again, and
    // the dead mount of the earlier run is still there.
    umount2(gMountPoint.c_str(), MNT_DETACH);
    if (mkdir(gMountPoint.c_str(), 0700) != 0 && errno != EEXIST) {
        say("cannot make %s: %s\n", gMountPoint.c_str(), strerror(errno));
        return 1;
    }
    umask(0);  // the kernel has applied the asking process's mask already
    {
        std::lock_guard<std::mutex> lock(gLock);
        loadProvider();
    }

    struct fuse_operations ops = {};
    ops.getattr = fsGetattr;
    ops.access = fsAccess;
    ops.opendir = fsOpendir;
    ops.readdir = fsReaddir;
    ops.releasedir = fsReleasedir;
    ops.mkdir = fsMkdir;
    ops.mknod = fsMknod;
    ops.unlink = fsUnlink;
    ops.rmdir = fsRmdir;
    ops.rename = fsRename;
    ops.chmod = fsChmod;
    ops.chown = fsChown;
    ops.truncate = fsTruncate;
    ops.utimens = fsUtimens;
    ops.open = fsOpen;
    ops.create = fsCreate;
    ops.read = fsRead;
    ops.write = fsWrite;
    ops.statfs = fsStatfs;
    ops.flush = fsFlush;
    ops.release = fsRelease;
    ops.fsync = fsFsync;

    // -f: stay in the foreground, init is the parent. allow_other: without it only root
    // could enter the mount. No default_permissions: the files' own owners and modes are
    // shown and not applied, since the point is to reach what the app's user cannot.
    std::string options = "allow_other,noexec,noatime,fsname=tm1709-rootfiles";
    char* arguments[] = {argv[0], const_cast<char*>("-f"), const_cast<char*>("-o"),
                         options.data(), gMountPoint.data(), nullptr};
    say("showing / at %s for root and %s (app id %u)\n", gMountPoint.c_str(), kProvider,
        gProviderAppId);
    int rc = fuse_main(5, arguments, &ops, nullptr);
    say("ended with %d\n", rc);
    return rc == 0 ? 1 : rc;  // never "success": init is to start it again
}
