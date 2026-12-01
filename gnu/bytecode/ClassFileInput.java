// Copyright (c) 1997, 2004, 2008  Per M.A. Bothner.
// This is free software;  for terms and warranty disclaimer see ./COPYING.

package gnu.bytecode;
import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassVisitor;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.FieldVisitor;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.commons.ClassRemapper;
import org.objectweb.asm.commons.Remapper;

/** Class to read a ClassType from a DataInputStream (.class file).
 *
 * <p>This class is the entry point through which {@code .class} files are
 * loaded into Kawa's type environment (the {@link Type#lookupType} registry).
 * The loading policy is implemented here:
 *
 * <ol>
 *   <li>Every class that is loaded lands in the runtime namespace
 *       {@value #RUNTIME_NAMESPACE}: a class {@code foo.Bar} becomes
 *       {@code gnu.kawa.runtime.foo.Bar}.  The whole class file is rewritten
 *       with ASM 9.6 ({@link ClassRemapper}) before it is parsed, so the
 *       class's own name, its super types, descriptors, signatures, frames,
 *       annotations and its instruction operands all agree on the new
 *       name.</li>
 *   <li>If that name is already taken in the environment, the two classes are
 *       compared by shape (access bits, super class, interfaces, field and
 *       method name/descriptor sets).  Identical shape: the existing
 *       {@code ClassType} is returned and the new bytes are dropped.  Different
 *       shape: the incoming class is renamed {@code Bar$_1} (then
 *       {@code Bar$_2}, ...) so both classes stay available under distinct
 *       names.  Both sides are fingerprinted in the namespace and a class's
 *       reference to itself becomes a fixed placeholder, so a copy that was
 *       renamed {@code $_N} is still recognised as the same class.</li>
 *   <li>Platform types ({@code java.*}, {@code javax.*}, {@code jdk.*},
 *       {@code sun.*}, {@code com.sun.*}, {@code org.w3c.*}, {@code org.xml.*},
 *       ASM itself, and anything already inside the namespace) are never
 *       relocated or renamed: they are owned by the platform loader, and a
 *       private copy under another name could not be linked to them anyway.
 *       Those are parsed under their own name, exactly as before.</li>
 * </ol>
 *
 * <p>Scope: this policy governs the .class <em>reading</em> path.  Classes that
 * Kawa itself generates and hands to {@link ArrayClassLoader} keep their
 * original names, because the compiler's module identity depends on
 * class name == module name.
 *
 * <p>Known ordering caveat: a reference to a class that has not been loaded yet
 * is rewritten to the namespace name without any suffix.  If that class later
 * turns out to collide and gets a {@code $_1} suffix, references emitted
 * earlier still name the unsuffixed class.  Load order therefore matters for
 * colliding classes; in the normal case (no collision) the mapping is stable.
 *
 * @author Per Bothner
 */

public class ClassFileInput extends DataInputStream
{
  ClassType ctype;
  InputStream str;

  /** Namespace every loaded class is placed in. */
  public static final String RUNTIME_NAMESPACE = "gnu.kawa.runtime";

  /** Same as {@link #RUNTIME_NAMESPACE}, in internal ({@code '/'}) form. */
  static final String RUNTIME_NAMESPACE_INTERNAL = "gnu/kawa/runtime";

  /** Suffix appended when a loaded class collides with a different class. */
  static final String COLLISION_SUFFIX = "$_";

  /** Highest collision index tried before giving up ({@code $_1 .. $_999}). */
  private static final int MAX_COLLISION_INDEX = 999;

  /** Names that are never relocated nor registered by this class. */
  private static final String[] PLATFORM_PREFIXES =
    { "java/", "javax/", "jdk/", "sun/", "com/sun/",
      "org/w3c/", "org/xml/", "org/objectweb/asm/",
      RUNTIME_NAMESPACE_INTERNAL + "/" };

  /** Shape mask used in fingerprints.
   *
   * <p>Only the bits whose meaning is the same in a class file and in
   * {@code java.lang.reflect.Modifier}: JVMS 4.1 assigns public {@code
   * 0x0001}, final {@code 0x0010}, interface {@code 0x0200}, abstract
   * {@code 0x0400}, annotation {@code 0x2000} and enum {@code 0x4000}, and
   * {@code java.lang.Class.getModifiers()} (JDK 21 API) is specified to
   * return those same JVM constants.  {@code ACC_SYNTHETIC} ({@code 0x1000})
   * is left out: it is an access flag of the class file but not one that
   * {@code getModifiers()} is specified to report, so including it would make
   * the two descriptions of one class disagree at random. */
  private static final int SHAPE_ACCESS_MASK = 0x0001 | 0x0010 | 0x0200
    | 0x0400 | 0x2000 | 0x4000; // public, final, interface, abstract,
                                // annotation, enum

  /** Allocated name (internal form) to class shape.
   * Concurrent, because classes can be read while another thread compiles. */
  private static final Map<String, String> allocatedShapes
    = new java.util.concurrent.ConcurrentHashMap<String, String>();

  /** Original name (internal form) to relocated name (internal form).
   * Concurrent for the same reason. */
  private static final Map<String, String> relocatedNames
    = new java.util.concurrent.ConcurrentHashMap<String, String>();

  public ClassFileInput (InputStream str)
       throws IOException
  {
    super(str);
  }

  public ClassFileInput (ClassType ctype, InputStream str)
       throws IOException, ClassFormatError
  {
    super(str);
    this.ctype = ctype;
    if (!readHeader())
      throw new ClassFormatError("invalid magic number");
    ctype.constants = readConstants();
    readClassInfo();
    readFields();
    readMethods();
    readAttributes(ctype);
  }
 
  /** Read a class (in .class format) from an InputStream.
    * @return A new ClassType object representing the class that was read.
    */
  public static ClassType readClassType (InputStream str)
       throws IOException, ClassFormatError
  {
    return readClassType (str, true);
  }

  /** Read a class, optionally applying the runtime-namespace policy.
   *
   * <p>{@code relocate} is meant for callers that need to introspect a class
   * which also exists, under its own name, in the running JVM: pass
   * {@code false} to get the bytes parsed verbatim.
   */
  public static ClassType readClassType (InputStream str, boolean relocate)
       throws IOException, ClassFormatError
  {
    return readClassType (readAll (str), relocate);
  }

  /** Read a class from an in-memory class file.
   *
   * @param bytes the class file, already read
   * @param relocate whether to apply the runtime-namespace policy
   */
  public static ClassType readClassType (byte[] bytes, boolean relocate)
       throws IOException, ClassFormatError
  {
    byte[] classBytes = bytes;
    if (relocate)
      {
        ClassReader reader;
        try
          {
            reader = new ClassReader (classBytes);
          }
        catch (RuntimeException ex)
          {
            throw new ClassFormatError (ex.toString());
          }
        String original = reader.getClassName();
        if (! isPlatformName (original))
          {
            String shape = shapeOf (reader, original);
            Resolution resolution = resolve (original, shape);
            if (resolution.reuse != null)
              return resolution.reuse;         // identical class: reuse it
            // resolve always answers with a namespace name, which differs
            // from the name in the file; rewrite the whole class to it.
            classBytes = relocate (classBytes, reader, original,
                                   resolution.name);
            relocateReferencesOfSelf (original, resolution.name);
            ClassType ctype = parse (classBytes);
            ClassType previous = register (ctype);
            if (previous != null)
              return previous;
            return ctype;
          }
      }
    return parse (classBytes);
  }

  /** Parse class bytes, bypassing the namespace policy.
   * Useful for callers that want the class exactly as it is on disk. */
  public static ClassType readClassTypeRaw (byte[] bytes)
       throws IOException, ClassFormatError
  {
    return parse (bytes);
  }

  private static ClassType parse (byte[] bytes)
       throws IOException, ClassFormatError
  {
    ClassType ctype = new ClassType ();
    new ClassFileInput (ctype, new ByteArrayInputStream (bytes));
    return ctype;
  }

  private static byte[] readAll (InputStream str) throws IOException
  {
    java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream ();
    byte[] buffer = new byte[8192];
    for (;;)
      {
        int count = str.read (buffer);
        if (count <= 0)
          break;
        out.write (buffer, 0, count);
      }
    return out.toByteArray ();
  }

  /* ------------------------------------------------------------------ */
  /* Runtime namespace policy                                           */
  /* ------------------------------------------------------------------ */

  /** Result of a name lookup: the name to use, and an already-loaded
   * identical class if there is one. */
  static final class Resolution
  {
    final String name;
    final ClassType reuse;

    Resolution (String name, ClassType reuse)
    {
      this.name = name;
      this.reuse = reuse;
    }
  }

  /** True for names owned by the platform loader (never relocated). */
  static boolean isPlatformName (String internalName)
  {
    if (internalName == null || internalName.length() == 0)
      return true;
    for (int i = 0;  i < PLATFORM_PREFIXES.length;  i++)
      {
        if (internalName.startsWith (PLATFORM_PREFIXES[i]))
          return true;
      }
    return false;
  }

  /** Look up or allocate the name a class should be loaded under.
   *
   * @param original the class's own name, in internal form
   * @param shape the class fingerprint, see {@link #shapeOf(ClassReader)}
   * @return the name to use and, when an identical class is already in the
   *   environment, that class
   */
  static synchronized Resolution resolve (String original, String shape)
  {
    String base = RUNTIME_NAMESPACE_INTERNAL + '/' + original;
    Resolution found = lookup (base, shape);
    if (found != null)
      return found;

    for (int i = 1;  i <= MAX_COLLISION_INDEX;  i++)
      {
        String candidate = base + COLLISION_SUFFIX + i;
        found = lookup (candidate, shape);
        if (found != null)
          return found;
      }
    throw new ClassFormatError
      ("cannot allocate a name for " + original.replace ('/', '.'));
  }

  /** Try one candidate name.
   * @return null if the name is taken by a class of a different shape, else
   *   the resolution (possibly pointing at the existing identical class)
   */
  private static Resolution lookup (String name, String shape)
  {
    String knownShape = allocatedShapes.get (name);
    if (knownShape != null)
      {
        if (knownShape.equals (shape))
          {
            // The name is already allocated to this exact shape.  It may
            // not be registered yet, because another thread is between
            // resolve() and register() with the same bytes.  Reusing the
            // name is still right: register() keeps whichever copy lands
            // first and returns it for the other one.
            ClassType existing
              = asClassType (Type.lookupType (name.replace ('/', '.')));
            return new Resolution (name, existing);
          }
        return null;
      }

    ClassType existing
      = asClassType (Type.lookupType (name.replace ('/', '.')));
    if (existing == null)
      {
        allocatedShapes.put (name, shape);
        return new Resolution (name, null);
      }
    String existingShape = shapeOfClassType (existing);
    if (existingShape != null && existingShape.equals (shape))
      {
        allocatedShapes.put (name, shape);
        return new Resolution (name, existing);
      }
    return null;
  }

  private static ClassType asClassType (Type type)
  {
    return type instanceof ClassType ? (ClassType) type : null;
  }

  /** Install a freshly read class in the environment.
   * <p>Synchronized on the same monitor as {@link #resolve}: the type
   * registry is a plain HashMap, and resolution followed by registration
   * must look atomic to a second thread that is reading the same class.
   * @return an already present class that must be used instead, or null
   */
  private static synchronized ClassType register (ClassType ctype)
  {
    String name = ctype.getName ();
    if (name == null)
      return null;
    String internal = internalize (name);
    if (isPlatformName (internal))
      return null;
    Type previous = Type.lookupType (name);
    if (previous instanceof ClassType && previous != ctype)
      {
        ClassType old = (ClassType) previous;
        String oldShape = shapeOfClassType (old);
        String newShape = shapeOfClassType (ctype);
        if (oldShape != null && oldShape.equals (newShape))
          return old;
      }
    Type.mapNameToType.put (name, ctype);
    return null;
  }

  private static String internalize (String name)
  {
    return name.replace ('.', '/');
  }

  /** Stands for the name of the class being fingerprinted, wherever a class
   * file refers to that class itself.  A fingerprint must not depend on which
   * name a class was filed under: the same class read twice may have been
   * renamed between the two reads (that is what {@code $_N} is for), and it
   * still has to be recognised as the same class. */
  private static final String SELF_NAME = "<self>";

  /** A class name as it appears in a fingerprint: in the namespace, or
   * {@link #SELF_NAME} for the class itself. */
  static String canonicalName (String internalName, String self)
  {
    if (internalName == null)
      return null;
    if (internalName.equals (self))
      return SELF_NAME;
    return mapName (internalName);
  }

  /** The same for a field or method descriptor: the class itself becomes
   * {@link #SELF_NAME} in every object type the descriptor mentions, arrays
   * included. */
  static String canonicalDescriptor (String descriptor, String self)
  {
    if (descriptor == null)
      return null;
    StringBuilder buf = new StringBuilder (descriptor.length ());
    int pos = 0;
    while (pos < descriptor.length ())
      {
        char ch = descriptor.charAt (pos);
        if (ch == 'L')
          {
            int end = descriptor.indexOf (';', pos);
            if (end < 0)
              {
                // Malformed descriptor: keep the remainder verbatim, so the
                // fingerprint still distinguishes what it can.
                buf.append (descriptor, pos, descriptor.length ());
                pos = descriptor.length ();
                break;
              }
            buf.append ('L');
            buf.append (canonicalName (descriptor.substring (pos + 1, end), self));
            buf.append (';');
            pos = end + 1;
          }
        else
          {
            buf.append (ch);
            pos++;
          }
      }
    return buf.toString ();
  }

  /** Record the mapping, so later classes referencing {@code original}
   * are rewritten to the name chosen for it. */
  static synchronized void relocateReferencesOfSelf (String original,
                                                     String effective)
  {
    relocatedNames.put (original, effective);
  }

  /** Rewrite a class file so that the class is named {@code effective}
   * and every reference to {@code original} points there too. */
  private static byte[] relocate (byte[] bytes, ClassReader reader,
                                  String original, String effective)
  {
    ClassWriter writer = new ClassWriter (0);
    Remapper remapper = new NamespaceRemapper (original, effective);
    reader.accept (new ClassRemapper (writer, remapper), 0);
    return writer.toByteArray ();
  }

  /** Maps a class name to the name it has in the runtime namespace.
   * Names already assigned keep their assignment; unknown non-platform
   * names get the plain namespace prefix. */
  static String mapName (String internalName)
  {
    if (internalName == null || internalName.length () == 0)
      return internalName;
    String known = relocatedNames.get (internalName);
    if (known != null)
      return known;
    if (isPlatformName (internalName))
      return internalName;
    return RUNTIME_NAMESPACE_INTERNAL + '/' + internalName;
  }

  /** Remapper for the loading path. */
  private static final class NamespaceRemapper extends Remapper
  {
    private final String original;
    private final String effective;

    NamespaceRemapper (String original, String effective)
    {
      this.original = original;
      this.effective = effective;
    }

    public String map (String internalName)
    {
      if (internalName == null)
        return null;
      if (internalName.equals (original))
        return effective;
      return mapName (internalName);
    }
  }

  /* ------------------------------------------------------------------ */
  /* Class fingerprints ("class 特征")                                  */
  /* ------------------------------------------------------------------ */

  /** Structural fingerprint of a class file, computed without parsing it.
   *
   * <p>Two classes with the same fingerprint have the same access bits, super
   * class, interface list, and the same set of field/method
   * name+descriptor pairs.
   *
   * <p>Every name is first put through {@link #canonicalName} and {@link
   * #canonicalDescriptor}, so the fingerprint of a class file and the
   * fingerprint of the same class already in the environment (whose names are
   * already the namespace ones) are comparable: both are expressed in the
   * namespace, and a reference to the class itself is replaced by
   * {@link #SELF_NAME} either way, since the class may end up under
   * {@code $_N} and must still be recognised as the same class.
   *
   * @param self the class's own name in internal form, as written in the file
   */
  static String shapeOf (ClassReader reader, String self)
  {
    final List<String> fields = new ArrayList<String> ();
    final List<String> methods = new ArrayList<String> ();
    final String[] superName = new String[1];
    final String[] interfaces = new String[1];
    final int[] access = new int[1];

    reader.accept (new ClassVisitor (Opcodes.ASM9)
      {
        public void visit (int version, int flags, String name,
                           String signature, String parent, String[] ifaces)
        {
          access[0] = flags;
          superName[0] = canonicalName (parent, self);
          if (ifaces == null)
            interfaces[0] = "";
          else
            {
              List<String> sorted = new ArrayList<String> ();
              for (int i = 0;  i < ifaces.length;  i++)
                sorted.add (canonicalName (ifaces[i], self));
              Collections.sort (sorted);
              StringBuilder buf = new StringBuilder ();
              for (int i = 0;  i < sorted.size ();  i++)
                {
                  if (i > 0)
                    buf.append (',');
                  buf.append (sorted.get (i));
                }
              interfaces[0] = buf.toString ();
            }
        }

        public FieldVisitor visitField (int flags, String name,
                                        String descriptor, String signature,
                                        Object value)
        {
          fields.add (name + ':' + canonicalDescriptor (descriptor, self));
          return null;
        }

        public MethodVisitor visitMethod (int flags, String name,
                                          String descriptor,
                                          String signature,
                                          String[] exceptions)
        {
          methods.add (name + ':' + canonicalDescriptor (descriptor, self));
          return null;
        }
      }, ClassReader.SKIP_CODE | ClassReader.SKIP_DEBUG
         | ClassReader.SKIP_FRAMES);

    return shape (access[0], superName[0], interfaces[0], fields, methods);
  }

  /** Structural fingerprint of a class already in the environment.
   * Returns null if the class cannot be described, which callers treat as
   * "different". */
  static String shapeOfClassType (ClassType ctype)
  {
    try
      {
        String self = internalize (ctype.getName ());
        // Use the field rather than getReflectClass(): the latter would try
        // to load the class by name, which is pointless for a class that was
        // just read out of a file.
        java.lang.Class<?> reflect = ctype.reflectClass;
        if (reflect != null)
          return shapeOfClass (reflect, self);
        return shapeOfModel (ctype, self);
      }
    catch (LinkageError ex)
      {
        // Describing a class through reflection needs its field and method
        // types to be resolvable; Class.getDeclaredFields() throws
        // NoClassDefFoundError (a LinkageError) when one of them is not.
        return null;
      }
    catch (RuntimeException ex)
      {
        return null;
      }
  }

  private static String shapeOfModel (ClassType ctype, String self)
  {
    List<String> fields = new ArrayList<String> ();
    for (Field field = ctype.getFields ();  field != null;  field = field.next)
      fields.add (field.getName () + ':'
                  + canonicalDescriptor (field.getType ().getSignature (), self));

    List<String> methods = new ArrayList<String> ();
    for (Method method = ctype.getMethods ();  method != null;
         method = method.next)
      methods.add (method.getName () + ':'
                   + canonicalDescriptor (method.getSignature (), self));

    List<String> ifaces = new ArrayList<String> ();
    if (ctype.interfaces != null)
      {
        for (int i = 0;  i < ctype.interfaces.length;  i++)
          ifaces.add (canonicalName
                      (internalize (ctype.interfaces[i].getName ()), self));
      }
    ClassType parent = ctype.getSuperclass ();
    String parentName = parent == null ? null
      : canonicalName (internalize (parent.getName ()), self);
    return shape (ctype.access_flags, parentName, join (ifaces), fields,
                  methods);
  }

  /** Structural fingerprint of a class known through reflection. */
  static String shapeOfClass (java.lang.Class<?> clazz, String self)
  {
    List<String> fields = new ArrayList<String> ();
    java.lang.reflect.Field[] declaredFields = clazz.getDeclaredFields ();
    for (int i = 0;  i < declaredFields.length;  i++)
      {
        fields.add (declaredFields[i].getName () + ':'
                    + canonicalDescriptor
                      (org.objectweb.asm.Type.getType
                       (declaredFields[i].getType ()).getDescriptor (), self));
      }

    List<String> methods = new ArrayList<String> ();
    java.lang.reflect.Method[] declaredMethods = clazz.getDeclaredMethods ();
    for (int i = 0;  i < declaredMethods.length;  i++)
      {
        methods.add (declaredMethods[i].getName () + ':'
                     + canonicalDescriptor
                       (org.objectweb.asm.Type.getMethodDescriptor
                        (declaredMethods[i]), self));
      }

    List<String> ifaces = new ArrayList<String> ();
    java.lang.Class<?>[] parentInterfaces = clazz.getInterfaces ();
    for (int i = 0;  i < parentInterfaces.length;  i++)
      ifaces.add (canonicalName
                  (internalize (parentInterfaces[i].getName ()), self));

    java.lang.Class<?> parent = clazz.getSuperclass ();
    String parentName = parent == null ? null
      : canonicalName (internalize (parent.getName ()), self);
    return shape (clazz.getModifiers (), parentName, join (ifaces), fields,
                  methods);
  }

  private static String shape (int access, String superName,
                               String interfaces, List<String> fields,
                               List<String> methods)
  {
    List<String> fieldCopy = new ArrayList<String> (fields);
    List<String> methodCopy = new ArrayList<String> (methods);
    Collections.sort (fieldCopy);
    Collections.sort (methodCopy);
    return "A:" + (access & SHAPE_ACCESS_MASK)
      + "|S:" + (superName == null ? "" : superName)
      + "|I:" + (interfaces == null ? "" : interfaces)
      + "|F:" + join (fieldCopy)
      + "|M:" + join (methodCopy);
  }

  private static String join (List<String> entries)
  {
    StringBuilder buf = new StringBuilder ();
    for (int i = 0;  i < entries.size ();  i++)
      {
        if (i > 0)
          buf.append (',');
        buf.append (entries.get (i));
      }
    return buf.toString ();
  }

  public boolean readHeader () throws IOException
  {
    int magic = readInt();
    if (magic != 0xcafebabe)
      return false;
    readFormatVersion();
    return true;
  }

  public void readFormatVersion () throws IOException
  {
    int minor = readUnsignedShort();
    int major = readUnsignedShort();
    ctype.classfileFormatVersion = major * 0x10000 + minor;
  }

  public ConstantPool readConstants () throws IOException
  {
    return new ConstantPool(this);
  }

  public void readClassInfo () throws IOException
  {
    ctype.access_flags = readUnsignedShort();
    CpoolClass clas;
    String name;

    ctype.thisClassIndex = readUnsignedShort();
    clas = getClassConstant(ctype.thisClassIndex);
    name = clas.name.string;
    ctype.this_name = name.replace('/', '.');
    ctype.setSignature("L"+name+";");

    ctype.superClassIndex = readUnsignedShort();
    if (ctype.superClassIndex == 0)
      ctype.setSuper((ClassType) null);
    else
      {
	clas = getClassConstant(ctype.superClassIndex);
	name = clas.name.string;
	ctype.setSuper(name.replace('/', '.'));
      }

    int nInterfaces = readUnsignedShort();
    if (nInterfaces > 0)
      {
	ctype.interfaces = new ClassType[nInterfaces];
	ctype.interfaceIndexes = new int[nInterfaces];
	for (int i = 0;  i < nInterfaces;  i++)
	  {
	    int index = readUnsignedShort();
	    ctype.interfaceIndexes[i] = index;
	    clas = (CpoolClass) ctype.constants.getForced(index,
							  ConstantPool.CLASS);
	    name = clas.name.string.replace('/', '.');
	    ctype.interfaces[i] = ClassType.make(name);
	  }
      }
  }

  public int readAttributes (AttrContainer container) throws IOException
  {
    int count = readUnsignedShort();
    Attribute last = container.getAttributes();
    for (int i = 0;  i < count;  i++)
      {
	if (last != null)
	  {
	    for (;;)
	      {
		Attribute next = last.getNext();
		if (next == null)
		  break;
		last = next;
	      }
	  }
	
	int index = readUnsignedShort();
	CpoolUtf8 nameConstant = (CpoolUtf8)
	  ctype.constants.getForced(index, ConstantPool.UTF8);
	int length = readInt();
	nameConstant.intern();
	Attribute attr = readAttribute(nameConstant.string, length, container);
	if (attr != null)
	  {
	    if (attr.getNameIndex() == 0)
	      attr.setNameIndex(index);
	    if (last == null)
	      container.setAttributes(attr);
	    else
	      {
		if (container.getAttributes()==attr)
		  { /* Move to end. */
		    container.setAttributes(attr.getNext());
		    attr.setNext(null);
		  }
		last.setNext(attr);
	      }
	    last = attr;
	  }
      }
    return count;
  }

  public final void skipAttribute (int length)
    throws IOException
  {
    int read = 0;
    while (read < length)
      {
	int skipped = (int) skip(length - read);
	if (skipped == 0)
	  {
	    if (read() < 0)
	      throw new java.io.EOFException
		("EOF while reading class files attributes"); 
	    skipped = 1;
	  }
	read += skipped;
      }
  }

  public Attribute readAttribute (String name, int length, AttrContainer container)
    throws IOException
  {
    if (name == "SourceFile" && container instanceof ClassType)
      {
	return new SourceFileAttr(readUnsignedShort(), (ClassType) container);
      }
    else if (name == "Code" && container instanceof Method)
      {
        CodeAttr code = new CodeAttr((Method) container);
        code.fixup_count = -1;
	code.setMaxStack(readUnsignedShort());
	code.setMaxLocals(readUnsignedShort());
	int code_len = readInt();
	byte[] insns = new byte[code_len];
	readFully(insns);
	code.setCode(insns);
	int exception_table_length = readUnsignedShort();
	for (int i = 0;  i < exception_table_length;  i++)
	  {
	    int start_pc = readUnsignedShort();
	    int end_pc = readUnsignedShort();
	    int handler_pc = readUnsignedShort();
	    int catch_type = readUnsignedShort();
	    code.addHandler(start_pc, end_pc, handler_pc, catch_type);
	  }
	readAttributes(code);
	return code;
      }
    else if (name == "LineNumberTable" && container instanceof CodeAttr)
      {
        int count = 2 * readUnsignedShort();
	short[] numbers = new short[count];
	for (int i = 0;  i < count;  i++)
	  {
	    numbers[i] = readShort();
	  }
	return new LineNumbersAttr(numbers, (CodeAttr) container);
      }
    else if (name == "LocalVariableTable" && container instanceof CodeAttr)
      {
	CodeAttr code = (CodeAttr) container;
	LocalVarsAttr attr = new LocalVarsAttr(code);
	Method method = attr.getMethod();
	if (attr.parameter_scope == null)
	  attr.parameter_scope = method.pushScope();
	Scope scope = attr.parameter_scope;
	if (scope.end == null)
	  scope.end = new Label(code.PC);
	ConstantPool constants = method.getConstants();
        int count = readUnsignedShort();
	int prev_start = scope.start.position;
	int prev_end = scope.end.position;
	for (int i = 0;  i < count;  i++)
	  {
	    Variable var = new Variable();
	    int start_pc = readUnsignedShort();
	    int end_pc = start_pc + readUnsignedShort();

	    if (start_pc != prev_start || end_pc != prev_end)
	      {
		while (scope.parent != null
		       && (start_pc < scope.start.position
			   || end_pc > scope.end.position))
		  scope = scope.parent;
		Scope parent = scope;
		scope = new Scope(new Label(start_pc), new Label(end_pc));
		scope.linkChild(parent);
		prev_start = start_pc;
		prev_end = end_pc;
	      }
	    scope.addVariable(var);
	    var.setName(readUnsignedShort(), constants);
	    var.setSignature(readUnsignedShort(), constants);
	    var.offset = readUnsignedShort();
	  }
	return attr;
      }
    else if (name == "Signature" && container instanceof Member)
      {
	return new SignatureAttr(readUnsignedShort(), (Member) container);
      }
    else if (name == "StackMapTable" && container instanceof CodeAttr)
      {
        byte[] data = new byte[length];
        readFully(data, 0, length);
        return new StackMapTableAttr(data, (CodeAttr) container);
      }
    else if ((name == "RuntimeVisibleAnnotations"
              || name == "RuntimeInvisibleAnnotations")
             && (container instanceof Field
                 || container instanceof Method
                 || container instanceof ClassType))
      {
        int numEntries = readUnsignedShort();
        AnnotationEntry[] entries = new AnnotationEntry[numEntries];
        for (int i = 0;  i < numEntries; i++)
          {
            entries[i] = RuntimeAnnotationsAttr.readAnnotationEntry(this, container.getConstants());
          }
        return new RuntimeAnnotationsAttr(name, entries, numEntries, container);
      }
    else if (name == "ConstantValue" && container instanceof Field)
      {
	return new ConstantValueAttr(readUnsignedShort());
      }
    else if (name == "InnerClasses" && container instanceof ClassType)
      {
        int count = 4 * readUnsignedShort();
	short[] data = new short[count]; 
	for (int i = 0;  i < count;  i++)
	  {
	    data[i] = readShort();
	  }
	return new InnerClassesAttr(data, (ClassType) container);
     }
    else if (name == "EnclosingMethod" && container instanceof ClassType)
      {
        int class_index = readUnsignedShort();
        int method_index = readUnsignedShort();
	return new EnclosingMethodAttr(class_index, method_index, (ClassType) container);
     }
    else if (name == "Exceptions" && container instanceof Method)
      {
	Method meth = (Method)container;
	int count = readUnsignedShort();
        short[] exn_indices = new short[count];
	for (int i = 0; i < count; ++i)
	  exn_indices[i] = readShort();
        meth.setExceptions(exn_indices);
	return meth.getExceptionAttr();
      }
    else if (name == "SourceDebugExtension" && container instanceof ClassType)
      {
	SourceDebugExtAttr attr
	  = new SourceDebugExtAttr((ClassType) container);
	byte[] data = new byte[length];
	readFully(data, 0, length);
	attr.data = data;
	attr.dlength = length;
	return attr;
      }
    else if (name == "AnnotationDefault" && container instanceof Method)
      {
        AnnotationEntry.Value value = RuntimeAnnotationsAttr.readAnnotationValue(this, container.getConstants());
        return new AnnotationDefaultAttr(name, value, container);
      }
    else
      {
	byte[] data = new byte[length];
	readFully(data, 0, length);
	return new MiscAttr(name, data);
      }
  }

  public void readFields () throws IOException
  {
    int nFields = readUnsignedShort();
    ConstantPool constants = ctype.constants;
    for (int i = 0;  i < nFields;  i++)
      {
	int flags = readUnsignedShort();
	int nameIndex = readUnsignedShort();
	int descriptorIndex = readUnsignedShort();
	Field fld = ctype.addField();
	fld.setName(nameIndex, constants);
	fld.setSignature(descriptorIndex, constants);
	fld.flags = flags;
	readAttributes(fld);
      }
  }

  public void readMethods () throws IOException
  {
    int nMethods = readUnsignedShort();
    for (int i = 0;  i < nMethods;  i++)
      {
	int flags = readUnsignedShort();
	int nameIndex = readUnsignedShort();
	int descriptorIndex = readUnsignedShort();
	Method meth = ctype.addMethod(null, flags);
	meth.setName(nameIndex);
	meth.setSignature(descriptorIndex);
	readAttributes(meth);
      }
  }

  CpoolClass getClassConstant (int index)
  {
    return (CpoolClass) ctype.constants.getForced(index, ConstantPool.CLASS);
  }
}
