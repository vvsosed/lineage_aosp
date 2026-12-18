package com.android.car.carlauncher.homescreen.debug;

import java.util.Arrays;
import java.util.List;

/** Run by test-text.sh on a PC, together with the DebugText.java of the launcher's patch. */
public class DebugTextTest {
    static int fails;

    static void check(String what, Object want, Object got) {
        if (!String.valueOf(want).equals(String.valueOf(got))) {
            System.out.println("FAIL " + what + ": want '" + want + "', got '" + got + "'");
            fails++;
        }
    }

    static String line(String raw) {
        DebugText.LogLine l = DebugText.LogLine.parse(raw);
        return l == null ? null : l.time + "|" + l.level + "|" + l.tag + "|" + l.message;
    }

    static String load(String earlier, String now) {
        return "" + DebugText.Stat.parse(now).loadSince(DebugText.Stat.parse(earlier));
    }

    static String crash(int user, String... lines) {
        DebugText.Crash c = DebugText.Crash.newest(Arrays.asList(lines), user);
        return c == null ? null : c.date + " " + c.time + " " + c.reason;
    }

    static String when(String stamp, int user) {
        return "        timestamp=" + stamp + ".123 pid=4321 realUid=1010123 packageUid=1010123"
                + " definingUid=1010123 user=" + user;
    }

    static String why(int reason, String name) {
        return "        process=com.example.app:remote reason=" + reason + " (" + name
                + ") subreason=0 (UNKNOWN) status=0";
    }

    public static void main(String[] args) {
        // The log: user ids as numbers and as names, tags with spaces and colons, empty texts
        check("plain", "14:32:07|E|Player|no source",
                line("12-17 14:32:07.123 1010123  4321  4330 E Player  : no source"));
        check("uid by name", "14:32:07|W|Net|time: out",
                line("12-17 14:32:07.123 u10_a123  4321  4330 W Net     : time: out"));
        check("empty text", "14:32:07|I|Tag|", line("12-17 14:32:07.123  1000   749   780 I Tag     : "));
        check("empty text, cut", "14:32:07|I|Tag|", line("12-17 14:32:07.123  1000   749   780 I Tag     :"));
        check("no tag", "14:32:07|I||x", line("12-17 14:32:07.123  1000   749   780 I         : x"));
        check("divider", null, line("--------- beginning of main"));
        check("nothing", null, line(""));
        DebugText.LogLine w = DebugText.LogLine.parse("12-17 14:32:07.123 1000 1 1 W Net: Time out");
        check("W from I", true, w.isAtLeast('I'));
        check("W from W", true, w.isAtLeast('W'));
        check("W from E", false, w.isAtLeast('E'));
        check("text", true, w.contains("time OUT".toLowerCase()));
        check("text in the tag", true, w.contains("net"));
        check("other text", false, w.contains("disk"));

        check("stack frame", true, DebugText.LogLine.parse(
                "12-17 14:32:07.123 1000 1 1 E AndroidRuntime: \tat com.example.Main.run(Main.java:1)")
                .isStackFrame());
        check("cause", false, DebugText.LogLine.parse(
                "12-17 14:32:07.123 1000 1 1 E AndroidRuntime: Caused by: java.io.IOException: at")
                .isStackFrame());

        // Load: half of the time that passed on the whole machine; unknown after a new start
        String a = "procs=2 pid=100 pss_kb=2048 ticks=500 total=10000";
        check("load", "50", load(a, "procs=2 pid=100 pss_kb=2048 ticks=900 total=10800"));
        check("load, a process ended", "0", load(a, "procs=1 pid=100 pss_kb=2048 ticks=400 total=10800"));
        check("load, started again", "-1", load(a, "procs=1 pid=200 pss_kb=2048 ticks=10 total=10800"));
        check("load, no time passed", "-1", load(a, a));
        check("load, first", -1, DebugText.Stat.parse(a).loadSince(null));
        check("memory", 2048, DebugText.Stat.parse(a).memoryKb);
        check("no answer", null, DebugText.Stat.parse(null));
        check("error answer", null, DebugText.Stat.parse("error: unknown request"));

        // Exits: only crashes, only of this user, the newest one wherever it stands
        check("none", null, crash(10, "ACTIVITY MANAGER PROCESS EXIT INFO", "package: com.example.app"));
        check("stopped by the user", null, crash(10, when("2026-12-17 14:00:00", 10), why(10, "USER REQUESTED")));
        check("exception", "2026-12-17 14:00:00 4", crash(10, when("2026-12-17 14:00:00", 10), why(4, "APP CRASH(EXCEPTION)")));
        check("native", "2026-12-17 14:00:00 5", crash(10, when("2026-12-17 14:00:00", 10), why(5, "APP CRASH(NATIVE)")));
        check("not responding", "2026-12-17 14:00:00 6", crash(10, when("2026-12-17 14:00:00", 10), why(6, "ANR")));
        check("another user's", null, crash(10, when("2026-12-17 14:00:00", 0), why(4, "APP CRASH(EXCEPTION)")));
        check("newest", "2026-12-17 15:00:00 5", crash(10,
                when("2026-12-17 14:00:00", 10), why(4, "APP CRASH(EXCEPTION)"),
                when("2026-12-17 15:00:00", 10), why(5, "APP CRASH(NATIVE)"),
                when("2026-12-17 16:00:00", 10), why(10, "USER REQUESTED"),
                when("2026-12-16 23:00:00", 10), why(6, "ANR")));
        System.out.println("failures: " + fails);
        System.exit(fails);
    }
}
