package gnu.kawa.io;

import gnu.lists.*;
import java.io.IOException;

/** An InPort for reading from a char array.
  * Essentially the same as an InPort wrapped around a CharArrayReader, but
  * more efficient because it uses the char array as the InPort's buffer. */

public class CharArrayInPort extends InPort
{
    static final Path stringPath = Path.valueOf(stringPathname);

    private AbstractCharVector string;
    /** Index in string corresponding to limit. */
    int limitIndex;
    int start, end; // currently only used if string!=null

    /** String element index (the argument to {@link #fill}) of the mark.
      * Only meaningful when {@code string != null} and a mark is active.
      * The buffer offsets in {@code pos} / {@code markPos} cannot be used
      * for reset: {@link #fill} moves to another fragment of the string,
      * and the characters between the fragments (across a gap) are not
      * part of the input. */
    int markIndex;

    public static CharArrayInPort make(CharSequence seq) {
        if (seq instanceof FString)
            return ((FString) seq).openReader(0, seq.length());
        else
            return make(seq, "");
    }

    public static CharArrayInPort make(CharSequence seq, CharSequence suffix) {
        int len1 = seq.length();
        int len2 = suffix.length();
        char[] buf = new char[len1+len2];
        if (seq instanceof String)
          ((String) seq).getChars(0, len1, buf, 0);
        else if (! (seq instanceof CharSeq))
          for (int i = len1; --i >= 0; )
            buf[i] = seq.charAt(i);
        else
          ((CharSeq) seq).getChars(0, len1, buf, 0);
        for (int i = len2; --i >= 0; )
            buf[i+len1] = suffix.charAt(i);
        return new CharArrayInPort(buf, len1+len2);
    }

  public CharArrayInPort (char[] buffer, int len)
  {
    super(NullReader.nullReader, stringPath);
    try
      {
	setBuffer(buffer);
      }
    catch (java.io.IOException ex)
      {
	throw new Error(ex.toString()); // Can't happen.
      }
    limit = len;
  }

  public CharArrayInPort (char[] buffer)
  {
    this(buffer, buffer.length);
  }

  public CharArrayInPort (String string)
  {
    this(string.toCharArray());
  }

    public CharArrayInPort(AbstractCharVector string, char[] buffer,
                           int start, int end) {
        this(buffer, 0);
        this.string = string;
        this.start = start;
        this.end = end;
        this.limitIndex = start;
    }

    @Override
    protected int fill(int len) throws java.io.IOException {
        if (string != null) {
            long result = string.getSegment(limitIndex);
            int where = (int) result;
            int size = (int) (result >> 32);
            if (size <= 0)
                return -1;
            limitIndex += size;
            if (limitIndex > end) {
                size -= limitIndex - end;
                limitIndex = end;
            }
            pos = where;
            limit = pos;
            return size;
        }
        return -1;

    }

    public void mark(int readAheadLimit) {
        synchronized (lock) {
            super.mark(readAheadLimit);
            if (string != null) {
                // limitIndex is the string index just past the current
                // fragment, and (limit - pos) chars of it are unread.
                markIndex = limitIndex - (limit - pos);
            }
        }
    }

    public void reset() throws IOException {
        synchronized (lock) {
            if (string != null) {
                if (readAheadLimit < 0)
                    throw new IOException ("mark invalid");
                // Go back to the marked string element and let the next
                // read() call fill() again.  Resetting pos to markPos
                // directly would only work while the mark and the current
                // position are in the same fragment: fill() sets pos to a
                // buffer offset of a different fragment, and the chars
                // between fragments (the gap) are not input.
                limitIndex = markIndex;
                pos = 0;
                limit = 0;
                readAheadLimit = -1;
            } else {
                super.reset();
            }
        }
    }
    /*
    public int read () throws java.io.IOException
  {
    if (pos >= limit)
      return -1;
    return super.read();
  }
    */
}
