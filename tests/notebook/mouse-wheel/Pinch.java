import android.os.SystemClock;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.MotionEvent;

import java.lang.reflect.Method;

/**
 * Test tool: injects a two-finger pinch as touchscreen events, the way the planned framework
 * change would produce it. Run on the device:
 *   CLASSPATH=/data/local/tmp/pinch.dex app_process / Pinch CX CY SPAN0 SPAN1 STEPS STEP_MS HOLD_MS up|cancel [h|v]
 */
public class Pinch {
    static Object sIm;
    static Method sInject;
    static Method sSetDisplay;

    static void inject(MotionEvent ev) throws Exception {
        sSetDisplay.invoke(ev, 0);
        sInject.invoke(sIm, ev, 2 /* wait for finish */);
        ev.recycle();
    }

    static MotionEvent make(long down, int action, int count, float cx, float cy, float span,
            boolean horizontal) {
        MotionEvent.PointerProperties[] props = new MotionEvent.PointerProperties[count];
        MotionEvent.PointerCoords[] coords = new MotionEvent.PointerCoords[count];
        for (int i = 0; i < count; i++) {
            props[i] = new MotionEvent.PointerProperties();
            props[i].id = i;
            props[i].toolType = MotionEvent.TOOL_TYPE_FINGER;
            coords[i] = new MotionEvent.PointerCoords();
            float off = (i == 0 ? -0.5f : 0.5f) * span;
            coords[i].x = cx + (horizontal ? off : 0);
            coords[i].y = cy + (horizontal ? 0 : off);
            coords[i].pressure = 1;
            coords[i].size = 1;
        }
        return MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, count, props, coords,
                0, 0, 1, 1, -1, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
    }

    public static void main(String[] a) throws Exception {
        // CX CY STEP_MS HOLD_MS up|cancel h|v SPAN0 SPAN1 ...   (SPAN0 is where the fingers go down)
        float cx = Float.parseFloat(a[0]), cy = Float.parseFloat(a[1]);
        long stepMs = Long.parseLong(a[2]), holdMs = Long.parseLong(a[3]);
        boolean cancel = a[4].equals("cancel");
        boolean horizontal = a[5].equals("h");
        Class<?> img = Class.forName("android.hardware.input.InputManagerGlobal");
        sIm = img.getMethod("getInstance").invoke(null);
        sInject = img.getMethod("injectInputEvent", InputEvent.class, int.class);
        sSetDisplay = MotionEvent.class.getMethod("setDisplayId", int.class);

        // "x" between two distances: cancel, and put the fingers down again at the next distance
        long start = SystemClock.uptimeMillis(), down = 0;
        float last = 0;
        boolean isDown = false;
        for (int i = 6; i < a.length; i++) {
            if (a[i].equals("x")) {
                inject(make(down, MotionEvent.ACTION_CANCEL, 2, cx, cy, last, horizontal));
                isDown = false;
                Thread.sleep(stepMs);
                continue;
            }
            last = Float.parseFloat(a[i]);
            if (!isDown) {
                down = SystemClock.uptimeMillis();
                inject(make(down, MotionEvent.ACTION_DOWN, 1, cx, cy, last, horizontal));
                inject(make(down, MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                        2, cx, cy, last, horizontal));
                isDown = true;
            } else {
                inject(make(down, MotionEvent.ACTION_MOVE, 2, cx, cy, last, horizontal));
            }
            Thread.sleep(stepMs);
        }
        Thread.sleep(holdMs);
        if (cancel) {
            inject(make(down, MotionEvent.ACTION_CANCEL, 2, cx, cy, last, horizontal));
        } else if (a[4].equals("pupcancel")) {
            // the second finger is lifted, the remaining one cancelled
            inject(make(down, MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    2, cx, cy, last, horizontal));
            inject(make(down, MotionEvent.ACTION_CANCEL, 1, cx, cy, last, horizontal));
        } else {
            inject(make(down, MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                    2, cx, cy, last, horizontal));
            inject(make(down, MotionEvent.ACTION_UP, 1, cx, cy, last, horizontal));
        }
        down = start;
        System.out.println("done " + (SystemClock.uptimeMillis() - down) + " ms");
    }
}
