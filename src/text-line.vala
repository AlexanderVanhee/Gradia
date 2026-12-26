public class Gd.TextLineFinder {
    private const int REACH_X = 120;
    private const int REACH_Y = 60;
    private const int MAX_RUN = 56;
    private const int NEAR_X = 24;
    private const int SNAP_DISTANCE = 6;
    private const int MIN_HEIGHT = 5;
    private const int CONTRAST = 48;
    private const double MIN_BACKGROUND = 0.35;
    private const double MAX_DENSITY = 0.75;
    private const double MIN_SPLIT = 0.3;
    private const double VALLEY = 0.2;
    private const double MIN_EDGE = 0.85;
    private const double PADDING = 0.12;

    private bool[,] ink;
    private int[] rows;
    private int[] strokes;
    private int x0;
    private int x1;
    private int y0;
    private int y1;
    private int max_run;

    public static bool find (PixelBuffer pixels, int x, int y, double scale, out float top, out float bottom) {
        top = bottom = 0;
        if (x < 0 || y < 0 || x >= pixels.width || y >= pixels.height)
            return false;
        var left = int.max (0, x - (int) (REACH_X * scale));
        var above = int.max (0, y - (int) (REACH_Y * scale));
        var finder = new TextLineFinder () {
            x1 = int.min (pixels.width, x + (int) (REACH_X * scale) + 1) - left,
            y1 = int.min (pixels.height, y + (int) (REACH_Y * scale) + 1) - above,
            max_run = (int) (MAX_RUN * scale)
        };
        int first, last;
        if (!finder.read_ink (pixels, left, above, x - left, y - above, scale))
            return false;
        if (!finder.find_line (x - left, y - above, scale, out first, out last))
            return false;
        if ((first == 0 && above > 0) || (last == finder.rows.length && above + last < pixels.height))
            return false;
        var pad = float.max (1, (float) ((last - first) * PADDING));
        top = above + first - pad;
        bottom = above + last + pad;
        return true;
    }

    private bool read_ink (PixelBuffer pixels, int left, int top, int x, int y, double scale) {
        unowned uint8[] data = pixels.bytes.get_data ();
        var counts = new int[4096];
        var sums = new int[4096, 3];
        int best = 0, total = 0;
        int rx = (int) (REACH_X * scale / 2), ry = (int) (REACH_Y * scale / 4);
        for (var py = int.max (0, y - ry); py < int.min (y1, y + ry); py++) {
            for (var px = int.max (0, x - rx); px < int.min (x1, x + rx); px++) {
                var i = (top + py) * pixels.stride + (left + px) * 4;
                var bin = (data[i] >> 4) << 8 | (data[i + 1] >> 4) << 4 | data[i + 2] >> 4;
                for (var c = 0; c < 3; c++)
                    sums[bin, c] += data[i + c];
                counts[bin]++;
                total++;
                if (counts[bin] > counts[best])
                    best = bin;
            }
        }
        if (counts[best] < total * MIN_BACKGROUND)
            return false;

        ink = new bool[y1, x1];
        for (var py = 0; py < y1; py++)
            for (var px = 0; px < x1; px++)
                for (var c = 0; c < 3; c++)
                    if ((data[(top + py) * pixels.stride + (left + px) * 4 + c] - sums[best, c] / counts[best]).abs () > CONTRAST)
                        ink[py, px] = true;
        return true;
    }

    private bool find_line (int x, int y, double scale, out int top, out int bottom) {
        top = bottom = 0;
        rows = new int[y1];
        strokes = new int[y1];
        clip_columns (x);
        clip_rows (y);
        clip_columns (x);
        for (var i = y0; i < y1; i++) {
            if (is_rule (i))
                continue;
            for (var px = x0; px < x1; px++) {
                if (!ink[i, px])
                    continue;
                rows[i]++;
                if (px == x0 || !ink[i, px - 1])
                    strokes[i]++;
            }
        }

        var row = -1;
        for (var d = 0; d <= (int) (SNAP_DISTANCE * scale) && row < 0; d++)
            row = has_ink (y - d) ? y - d : has_ink (y + d) ? y + d : -1;
        if (row < 0)
            return false;
        top = row;
        bottom = row + 1;
        while (has_ink (top - 1))
            top--;
        while (has_ink (bottom))
            bottom++;
        split_merged_lines (y, ref top, ref bottom);
        top = include_marks (top, bottom);

        int total = 0, near = 0;
        for (var i = top; i < bottom; i++) {
            total += rows[i];
            for (var px = int.max (x0, x - (int) (NEAR_X * scale)); px < int.min (x1, x + (int) (NEAR_X * scale) + 1); px++)
                near += (int) ink[i, px];
        }
        return near > 0 && bottom - top >= MIN_HEIGHT && total <= MAX_DENSITY * (bottom - top) * (x1 - x0);
    }

    private bool has_ink (int row) {
        return row >= y0 && row < y1 && rows[row] > 0;
    }

    private int longest_run (int x, int y, int dx, int dy) {
        int run = 0, longest = 0;
        for (; x < x1 && y < y1; x += dx, y += dy) {
            run = ink[y, x] ? run + 1 : 0;
            longest = int.max (longest, run);
        }
        return longest;
    }

    private bool is_rule (int y) {
        return longest_run (x0, y, 1, 0) > max_run;
    }

    private bool is_edge (int x) {
        return longest_run (x, y0, 0, 1) > double.min (max_run, (y1 - y0) * MIN_EDGE);
    }

    private void clip_columns (int x) {
        int left = x, right = x + 1;
        while (left > x0 && !is_edge (left - 1))
            left--;
        while (right < x1 && !is_edge (right))
            right++;
        x0 = left;
        x1 = right;
    }

    private void clip_rows (int y) {
        int top = y, bottom = y + 1;
        while (top > y0 && !is_rule (top - 1))
            top--;
        while (bottom < y1 && !is_rule (bottom))
            bottom++;
        y0 = top;
        y1 = bottom;
    }

    private void split_merged_lines (int y, ref int top, ref int bottom) {
        while (true) {
            var margin = int.max (MIN_HEIGHT, (int) ((bottom - top) * MIN_SPLIT));
            var peak = 0;
            foreach (var count in strokes[top:bottom])
                peak = int.max (peak, count);
            var valley = -1;
            for (var i = top + margin; i < bottom - margin; i++)
                if (strokes[i] <= peak * VALLEY && (valley < 0 || strokes[i] < strokes[valley]))
                    valley = i;
            if (valley < 0)
                return;
            if (y < valley)
                bottom = valley;
            else
                top = valley + 1;
        }
    }

    private int include_marks (int top, int bottom) {
        var height = bottom - top;
        var mark = top - 1;
        while (mark >= y0 && !has_ink (mark))
            mark--;
        var gap = top - 1 - mark;
        var mark_top = mark;
        while (has_ink (mark_top - 1))
            mark_top--;
        return mark >= y0 && gap <= height / 5 && mark_top > y0 && mark + 1 - mark_top <= height / 3 ? mark_top : top;
    }
}
