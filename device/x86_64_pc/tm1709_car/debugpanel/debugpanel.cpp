/*
 * tm1709-debugpanel: what the debug panel of the car's home screen shows.
 *
 * The panel is part of the car launcher (patches/packages/apps/Car/Launcher/0002). An app,
 * the launcher too, cannot get this data by itself: Android asks the user in a dialog, every
 * time, before an app reads the log; nothing tells an app how much processor time another one
 * uses; and the rights for the rest would have to be given to the launcher of every car
 * product. So this program collects it, as root in the su domain (userdebug and eng builds
 * only, like the boot log service), and only the notebook's car product has it.
 *
 * It listens on the abstract socket "car_debug_panel". Every connection sends one line:
 *
 *   stat UID                         answer: "procs=N pid=P pss_kb=K ticks=T total=A" for all
 *                                    processes of that user id. T and A are processor time, of
 *                                    these processes and of the whole machine, since the
 *                                    start; the load is the quotient of two differences. The
 *                                    line may be sent again and again on one connection.
 *   log all LEVEL COUNT              the log (main, system, crash), starting COUNT lines back
 *   log UID PACKAGE LEVEL COUNT      the same, only lines that this user id wrote, and from the
 *                                    level I on lines of others that name the package ("ANR in
 *                                    ...", "Process ... has died"). COUNT 0: from the oldest
 *                                    line there is. It runs until the other side closes.
 *   exits PACKAGE                    Android's list of how the package's processes ended
 *   clear PACKAGE USER               deletes the app's data ("pm clear"), answers "Success"
 *
 * Who may ask: only processes in the domain of apps signed with the platform key (launcher,
 * SystemUI, ...), which the kernel names for every connection (SO_PEERSEC), and root's own
 * shell. Such apps may hold the permissions for all of this anyway; a socket without the
 * check would give the log to every installed app, because in a userdebug build each domain
 * may connect to su.
 *
 *   tm1709-debugpanel                the service
 *   tm1709-debugpanel --stdin        one connection on standard input and output (tests)
 */
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#include <algorithm>
#include <string>
#include <vector>

#ifndef TOOLS
#define TOOLS "/system/bin/"        // the test puts stand-ins here
#endif

static const char kSocket[] = "car_debug_panel";

static bool writeAll(int fd, const char* p, size_t n) {
    while (n > 0) {
        ssize_t w = write(fd, p, n);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) return false;
        p += w;
        n -= static_cast<size_t>(w);
    }
    return true;
}

static bool writeLine(int fd, const std::string& s) { return writeAll(fd, (s + "\n").data(), s.size() + 1); }

// The whole of a small file of /proc.
static std::string slurp(const std::string& path) {
    std::string out;
    int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return out;
    char buf[4096];
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0) out.append(buf, static_cast<size_t>(n));
    close(fd);
    return out;
}

static bool isNumber(const std::string& s) {
    if (s.empty() || s.size() > 9) return false;
    for (char c : s) if (!isdigit(static_cast<unsigned char>(c))) return false;
    return true;
}

static bool isPackage(const std::string& s) {
    if (s.empty() || s.size() > 255 || !isalpha(static_cast<unsigned char>(s[0]))) return false;
    for (char c : s) if (!isalnum(static_cast<unsigned char>(c)) && c != '.' && c != '_') return false;
    return true;
}

static bool isLevel(const std::string& s) { return s.size() == 1 && strchr("VDIWEF", s[0]); }

// --- stat -----------------------------------------------------------------------------------

static std::string stat(uid_t uid) {
    unsigned long long total = 0, ticks = 0, pss = 0;
    int procs = 0, first = 0;

    // "cpu  user nice system idle iowait irq softirq steal guest guest_nice": guest time is
    // in user already.
    std::string cpu = slurp("/proc/stat");
    const char* p = cpu.c_str() + (cpu.compare(0, 4, "cpu ") == 0 ? 4 : 0);
    for (int i = 0; i < 8; i++) {
        char* end;
        total += strtoull(p, &end, 10);
        p = end;
    }
    DIR* dir = opendir("/proc");
    if (dir == nullptr) return "error: /proc";
    while (dirent* e = readdir(dir)) {
        if (!isNumber(e->d_name)) continue;
        std::string base = std::string("/proc/") + e->d_name;
        struct stat st;
        if (::stat(base.c_str(), &st) != 0 || st.st_uid != uid) continue;
        // "pid (name) state ppid ...": the name can hold spaces and brackets. User and system
        // time are the 12th and 13th field after it, counted from the state as the first.
        std::string line = slurp(base + "/stat");
        size_t close = line.rfind(')');
        if (close == std::string::npos) continue;
        char state = 0;
        unsigned long long ut = 0, sy = 0;
        if (sscanf(line.c_str() + close + 1, " %c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %llu %llu",
                   &state, &ut, &sy) != 3 || state == 'Z') continue;
        int pid = atoi(e->d_name);
        procs++;
        ticks += ut + sy;
        if (first == 0 || pid < first) first = pid;
        std::string mem = slurp(base + "/smaps_rollup");
        size_t at = mem.find("\nPss:");
        if (at != std::string::npos) pss += strtoull(mem.c_str() + at + 5, nullptr, 10);
    }
    closedir(dir);
    char out[160];
    snprintf(out, sizeof out, "procs=%d pid=%d pss_kb=%llu ticks=%llu total=%llu", procs, first, pss, ticks, total);
    return out;
}

// --- other programs -------------------------------------------------------------------------

static pid_t spawn(const std::vector<std::string>& args, int out, const std::vector<int>& closeInChild) {
    pid_t pid = fork();
    if (pid != 0) return pid;
    int null = open("/dev/null", O_RDWR);
    dup2(out, 1);
    dup2(null, 0);
    dup2(null, 2);
    for (int fd : closeInChild) if (fd > 2) close(fd);
    if (out > 2) close(out);
    if (null > 2) close(null);
    std::vector<char*> argv;
    for (const std::string& a : args) argv.push_back(const_cast<char*>(a.c_str()));
    argv.push_back(nullptr);
    execv(argv[0], argv.data());
    _exit(127);
}

static void run(const std::vector<std::string>& args, int out) {
    pid_t pid = spawn(args, out, {});
    int status;
    if (pid > 0) while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
}

// A line of "logcat -v threadtime -v uid": "12-17 18:48:49.614 10120   749   866 D Tag: text".
static bool wanted(const std::string& line, const std::string& uid, const std::string& package) {
    // The first six words: date, time, user id, process, thread, level.
    std::string word[6];
    size_t at = 0;
    for (std::string& w : word) {
        at = line.find_first_not_of(' ', at);
        if (at == std::string::npos) return false;       // a divider, an empty line
        size_t end = std::min(line.find(' ', at), line.size());
        w = line.substr(at, end - at);
        at = end;
    }
    if (word[2] == uid) return true;
    if (word[5] == "V" || word[5] == "D") return false;
    // The name itself or a class in it (com.example.Main), not the beginning of another package's
    // name (com.example2, com.example.more: packages are written in small letters).
    for (at = line.find(package, at); at != std::string::npos; at = line.find(package, at + 1)) {
        char before = at == 0 ? ' ' : line[at - 1];
        size_t end = at + package.size();
        char after = end >= line.size() ? ' ' : line[end];
        auto inName = [](char c) { return isalnum(static_cast<unsigned char>(c)) || c == '_'; };
        if (!inName(before) && before != '.' && !inName(after)
            && !(after == '.' && end + 1 < line.size() && islower(static_cast<unsigned char>(line[end + 1])))) return true;
    }
    return false;
}

static void streamLog(int in, int out, const std::string& uid, const std::string& package,
                      const std::string& level, const std::string& count) {
    std::vector<std::string> args = {TOOLS "logcat", "-b", "main,system,crash", "-v", "threadtime", "-v", "uid"};
    if (count != "0") args.insert(args.end(), {"-T", count});
    args.push_back("*:" + level);
    int pipefd[2];
    if (pipe2(pipefd, O_CLOEXEC) != 0) return;
    pid_t pid = spawn(args, pipefd[1], {pipefd[0], in, out});
    close(pipefd[1]);

    std::string rest, send;
    char buf[65536];
    pollfd fds[2] = {{pipefd[0], POLLIN, 0}, {in, POLLIN | POLLRDHUP, 0}};
    for (;;) {
        if (poll(fds, 2, -1) < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (fds[1].revents != 0) break;            // the other side closed (it has nothing to say)
        if (fds[0].revents == 0) continue;
        ssize_t n = read(pipefd[0], buf, sizeof buf);
        if (n <= 0) break;
        rest.append(buf, static_cast<size_t>(n));
        send.clear();
        size_t from = 0;
        for (size_t nl; (nl = rest.find('\n', from)) != std::string::npos; from = nl + 1) {
            std::string line = rest.substr(from, nl - from);
            if (package.empty() || wanted(line, uid, package)) send += line + "\n";
        }
        rest.erase(0, from);
        if (!send.empty() && !writeAll(out, send.data(), send.size())) break;
    }
    close(pipefd[0]);
    if (pid > 0) {
        kill(pid, SIGKILL);
        int status;
        waitpid(pid, &status, 0);
    }
}

// --- one connection -------------------------------------------------------------------------

static bool readRequest(int fd, std::string* line, int timeoutMs) {
    line->clear();
    for (char c; line->size() < 600;) {
        pollfd p = {fd, POLLIN, 0};
        int r = poll(&p, 1, timeoutMs);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0 || read(fd, &c, 1) != 1) return false;
        if (c == '\n') return true;
        line->push_back(c);
    }
    return false;
}

static std::vector<std::string> split(const std::string& s) {
    std::vector<std::string> out;
    size_t from = 0;
    while (from <= s.size()) {
        size_t to = s.find(' ', from);
        if (to == std::string::npos) to = s.size();
        out.push_back(s.substr(from, to - from));
        from = to + 1;
    }
    return out;
}

static void serve(int in, int out) {
    std::string line;
    if (!readRequest(in, &line, 5000)) return;
    for (;;) {
        std::vector<std::string> w = split(line);
        if (w[0] == "stat" && w.size() == 2 && isNumber(w[1])) {
            if (!writeLine(out, stat(static_cast<uid_t>(atol(w[1].c_str()))))) return;
            if (!readRequest(in, &line, 60000)) return;
            continue;
        }
        if (w[0] == "log" && w.size() == 4 && w[1] == "all" && isLevel(w[2]) && isNumber(w[3])) {
            streamLog(in, out, "", "", w[2], w[3]);
        } else if (w[0] == "log" && w.size() == 5 && isNumber(w[1]) && isPackage(w[2]) && isLevel(w[3])
                   && isNumber(w[4])) {
            streamLog(in, out, w[1], w[2], w[3], w[4]);
        } else if (w[0] == "exits" && w.size() == 2 && isPackage(w[1])) {
            run({TOOLS "dumpsys", "activity", "exit-info", w[1]}, out);
        } else if (w[0] == "clear" && w.size() == 3 && isPackage(w[1]) && isNumber(w[2])) {
            run({TOOLS "pm", "clear", "--user", w[2], w[1]}, out);
        } else {
            writeLine(out, "error: unknown request");
        }
        return;
    }
}

// "u:r:platform_app:s0:c522,c768": the domain is the third part.
static bool mayAsk(int fd) {
    char context[256] = "";
    socklen_t n = sizeof context - 1;
    if (getsockopt(fd, SOL_SOCKET, SO_PEERSEC, context, &n) != 0) return false;
    char domain[64] = "";
    if (sscanf(context, "%*[^:]:%*[^:]:%63[^:]", domain) != 1) return false;
    return strcmp(domain, "platform_app") == 0 || strncmp(domain, "platform_app_", 13) == 0
        || strcmp(domain, "su") == 0;
}

int main(int argc, char** argv) {
    signal(SIGPIPE, SIG_IGN);
    if (argc == 2 && strcmp(argv[1], "--stdin") == 0) {
        serve(0, 1);
        return 0;
    }
    signal(SIGCHLD, SIG_IGN);                      // a connection's process leaves no zombie

    int listener = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    sockaddr_un addr = {};
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path + 1, kSocket, sizeof kSocket - 1);
    socklen_t len = static_cast<socklen_t>(offsetof(sockaddr_un, sun_path) + 1 + sizeof kSocket - 1);
    if (listener < 0 || bind(listener, reinterpret_cast<sockaddr*>(&addr), len) != 0 || listen(listener, 8) != 0) {
        perror("tm1709-debugpanel");
        return 1;
    }
    for (;;) {
        int fd = accept4(listener, nullptr, nullptr, SOCK_CLOEXEC);
        if (fd < 0) {
            if (errno != EINTR && errno != ECONNABORTED) sleep(1);
            continue;
        }
        if (mayAsk(fd) && fork() == 0) {
            close(listener);
            signal(SIGCHLD, SIG_DFL);
            serve(fd, fd);
            _exit(0);
        }
        close(fd);
    }
}
