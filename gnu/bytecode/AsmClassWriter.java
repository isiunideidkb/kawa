// Copyright (c) 2026  Kawa (Scheme-only) contributors.
// This is free software;  for terms and warranty disclaimer see ./COPYING.

package gnu.bytecode;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.objectweb.asm.AnnotationVisitor;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.FieldVisitor;
import org.objectweb.asm.Handle;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.Type;

/**
 * Class-file emitter, implemented on top of ASM 9.6.
 *
 * <p>This replaces the hand-rolled serializer that used to live in
 * {@link ClassType#writeToStream}.  The public API of {@code gnu.bytecode}
 * is unchanged: a client still builds a {@link ClassType} with
 * {@code addField}/{@code addMethod}/{@code CodeAttr.emitXxx} and still
 * calls {@code writeToArray}/{@code writeToStream}.  Only the back end
 * changed: instead of walking a constant pool and a byte array by hand, the
 * model is replayed into an ASM {@link ClassWriter}, which owns the constant
 * pool, the branch encoding and the class-file framing.
 *
 * <p>Division of labour:
 * <ul>
 *   <li>{@code CodeAttr} remains the assembler.  It decides the instruction
 *       encoding (including branch shortening), allocates local slots, builds
 *       the exception table, and computes the stack map from its own type
 *       model.  Every class it assembles is version 50 or later, so there is
 *       no {@code jsr}/{@code ret} mode.  Its instruction array is final
 *       after {@code processFixups}.</li>
 *   <li>This class decodes that array and replays it into a
 *       {@link MethodVisitor}, together with the line-number table,
 *       the local-variable table, the exception table and the stack-map
 *       frames.</li>
 *   <li>ASM assigns constant-pool indices, encodes branches and switches,
 *       and writes the class file.  It is constructed with {@code flags = 0},
 *       so it neither recomputes {@code max_stack}/{@code max_locals} (the
 *       values from {@code CodeAttr} are used, see
 *       {@code ClassWriter.COMPUTE_MAXS}) nor the frames (see
 *       {@code ClassWriter.COMPUTE_FRAMES}, which ignores
 *       {@code visitFrame} altogether).  Recomputing frames is not
 *       desirable here: the frames {@code CodeAttr} computed know the
 *       superclasses of classes that are being generated in the same
 *       compilation, while a recomputation would have to infer them from
 *       whatever is loadable at that moment.</li>
 * </ul>
 *
 * <p>Attributes: every attribute that the model represents is translated
 * into the corresponding ASM call (class header, source, inner classes,
 * enclosing method, signature, annotations, annotation default, constant
 * value, exceptions, line numbers, local variables, stack map).  The visits
 * follow the order {@code ClassVisitor} documents: after {@code visit} come
 * {@code visitSource}, {@code visitOuterClass}, the annotations and
 * attributes of the class, then its inner classes, fields and methods.
 *
 * <p>Uninterpreted attributes ({@link MiscAttr} and any other subclass of
 * {@link gnu.bytecode.Attribute} with no handler here): ASM writes the body
 * returned by {@link org.objectweb.asm.Attribute#write} verbatim, so only an
 * empty body can be re-emitted.  A body of any length may embed
 * constant-pool indices of the source class, and ASM builds a different
 * pool, so copying it would yield a class file whose indices point at
 * unrelated entries - a silently corrupt result.  {@link #rawAttribute}
 * therefore accepts zero-length bodies only (the {@code Deprecated} and
 * {@code Synthetic} markers, whose {@code attribute_length} JVMS 4.7.15 and
 * 4.7.8 require to be zero) and rejects everything else with a
 * {@link ClassFormatError} naming the attribute; nothing is dropped
 * silently.  Attribute names ASM generates itself ({@code Code},
 * {@code StackMapTable}, {@code BootstrapMethods}) are never copied raw,
 * since that would duplicate them.
 *
 * <p>Constant pool: {@code ClassType.constants} is still built, because
 * attributes such as {@code InnerClasses} and the {@code *Attr} classes
 * store indices into it, but it is only a lookup table while translating:
 * ASM interns its own entries, so an index read from the model is used to
 * look an entry up and the value behind it is then handed to ASM.
 */
final class AsmClassWriter implements Opcodes
{
  private AsmClassWriter ()
  {
  }

  /**
   * Flags for the {@link ClassWriter}.
   *
   * <p>Zero, deliberately: {@code ClassWriter(int)} accepts only
   * {@code COMPUTE_MAXS} and {@code COMPUTE_FRAMES}.  With
   * {@code COMPUTE_MAXS} the arguments of {@code visitMaxs} are ignored and
   * both limits are derived from the bytecode; with {@code COMPUTE_FRAMES}
   * the {@code visitFrame} calls are ignored too and the frames are
   * recomputed from scratch (and it implies {@code COMPUTE_MAXS}).  Neither
   * is wanted: {@code CodeAttr} has already computed the limits and, for
   * class files of version 50 and later, the frames, using its own type
   * model - the only model that knows the super classes of classes being
   * generated in the same compilation.  Recomputing them would need those
   * hierarchies to be loadable, which they are not before the class files
   * exist.  Zero is the documented way to say "the values I visit are final".
   */
  private static final int WRITER_FLAGS = 0;

  /** Emit {@code ctype} and return the class-file bytes. */
  static byte[] write (ClassType ctype)
  {
    if (ctype.this_name == null)
      throw new ClassFormatError ("attempt to write ClassType with no name");

    ClassWriter cw = new ClassWriter (WRITER_FLAGS);
    writeHeader (ctype, cw);
    writeFields (ctype, cw);
    writeMethods (ctype, cw);
    cw.visitEnd ();
    return cw.toByteArray ();
  }

  /* ------------------------------------------------------------------ */
  /* Class header                                                       */
  /* ------------------------------------------------------------------ */

  private static void writeHeader (ClassType ctype, ClassWriter cw)
  {
    ClassType[] interfaces = ctype.interfaces;
    String[] ifaceNames = null;
    if (interfaces != null && interfaces.length > 0)
      {
        ifaceNames = new String[interfaces.length];
        for (int i = 0;  i < interfaces.length;  i++)
          ifaceNames[i] = interfaces[i].getInternalName();
      }

    ClassType superClass = ctype.getSuperclass();
    String name = ctype.getInternalName();
    String superName;
    // JVMS 4.1: a module-info class has no super class (super_class_index
    // must be zero), an interface's super class is java.lang.Object, and
    // java.lang.Object is the only class whose super_class_index is zero.
    if ((ctype.access_flags & ACC_MODULE) != 0)
      superName = null;
    else if ("java/lang/Object".equals(name))
      superName = null;
    else if (superClass != null)
      superName = superClass.getInternalName();
    else
      superName = "java/lang/Object";   // an interface, or a model without one

    int major = ctype.getClassfileMajorVersion() & 0xFFFF;
    if (major < 50)
      throw new ClassFormatError
        ("class file version " + major + " is not supported:"
         + " this writer emits version 50 and later");
    int version = ((ctype.getClassfileMinorVersion() & 0xFFFF) << 16) | major;

    cw.visit(version, ctype.access_flags, ctype.getInternalName(),
             signatureOf(ctype), superName, ifaceNames);

    // The order ClassVisitor documents for this group: visitSource, then
    // visitOuterClass, then the class's annotations and attributes; the
    // inner-class entries belong to the group with fields and methods.
    writeSource(ctype, cw);
    writeEnclosingMethod(ctype, cw);
    writeClassAnnotations(ctype, cw);
    writeRawClassAttributes(ctype, cw);
    writeInnerClasses(ctype, cw);
  }

  private static void writeSource (ClassType ctype, ClassWriter cw)
  {
    String sourceFile = null;
    String debugExtension = null;
    for (gnu.bytecode.Attribute attr = ctype.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped())
          continue;
        if (attr instanceof SourceFileAttr)
          sourceFile = ((SourceFileAttr) attr).getSourceFile();
        else if (attr instanceof SourceDebugExtAttr)
          {
            SourceDebugExtAttr sde = (SourceDebugExtAttr) attr;
            if (sde.data != null && sde.dlength > 0)
              {
                // UTF-8 is mandatory in every JVM, so the charset lookup
                // cannot fail (java.nio.charset.StandardCharsets).
                debugExtension
                  = new String (sde.data, 0, sde.dlength,
                                java.nio.charset.StandardCharsets.UTF_8);
              }
          }
      }
    if (sourceFile != null || debugExtension != null)
      // Each of the two arguments is optional: ASM writes the SourceFile
      // attribute only when sourceFile is non-null, and the
      // SourceDebugExtension attribute only when debugExtension is.
      cw.visitSource (sourceFile, debugExtension);
  }

  private static void writeInnerClasses (ClassType ctype, ClassWriter cw)
  {
    for (gnu.bytecode.Attribute attr = ctype.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof InnerClassesAttr))
          continue;
        InnerClassesAttr ica = (InnerClassesAttr) attr;
        if (ica.data == null)
          continue;
        if (ica.data.length < 4 * ica.count)
          throw new ClassFormatError
            ("InnerClasses attribute has " + ica.data.length
             + " shorts but " + ica.count + " entries");
        ConstantPool constants = ctype.constants;
        for (int i = 0;  i < ica.count;  i++)
          {
            int innerIndex = ica.data[4 * i] & 0xFFFF;
            int outerIndex = ica.data[4 * i + 1] & 0xFFFF;
            int nameIndex = ica.data[4 * i + 2] & 0xFFFF;
            String innerName = className(constants, innerIndex);
            if (innerName == null)
              throw new ClassFormatError
                ("InnerClasses entry " + i + " has no inner class");
            String outerName
              = outerIndex == 0 ? null : className(constants, outerIndex);
            if (outerIndex != 0 && outerName == null)
              throw new ClassFormatError
                ("InnerClasses entry " + i + " has an invalid outer class");
            // JVMS 4.7.6: inner_name_index may be zero for an anonymous
            // class; ASM represents that as a null name.
            cw.visitInnerClass(innerName, outerName,
                               nameIndex == 0 ? null
                               : utf8(constants, nameIndex),
                               ica.data[4 * i + 3] & 0xFFFF);
          }
      }
  }

  private static void writeEnclosingMethod (ClassType ctype, ClassWriter cw)
  {
    for (gnu.bytecode.Attribute attr = ctype.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof EnclosingMethodAttr))
          continue;
        EnclosingMethodAttr em = (EnclosingMethodAttr) attr;
        if (em.method != null)
          {
            Method method = em.method;
            cw.visitOuterClass(method.getDeclaringClass().getInternalName(),
                               method.getName(), method.getSignature());
          }
        else
          {
            ConstantPool constants = ctype.constants;
            String owner = className(constants, em.class_index);
            if (owner == null)
              throw new ClassFormatError
                ("EnclosingMethod has an invalid class index");
            String name = null;
            String descriptor = null;
            if (em.method_index != 0)
              {
                CpoolEntry entry = constants.getPoolEntry(em.method_index);
                if (entry instanceof CpoolNameAndType)
                  {
                    CpoolNameAndType nat = (CpoolNameAndType) entry;
                    name = nat.getName().getString();
                    descriptor = nat.getType().getString();
                  }
              }
            cw.visitOuterClass(owner, name, descriptor);
          }
      }
  }

  /* ------------------------------------------------------------------ */
  /* Fields                                                             */
  /* ------------------------------------------------------------------ */

  private static void writeFields (ClassType ctype, ClassWriter cw)
  {
    for (Field field = ctype.getFields();  field != null;  field = field.next)
      {
        gnu.bytecode.Type ftype = field.getType();
        String descriptor = ftype.getSignature();
        Object value = constantValue(field, ctype);
        FieldVisitor fv
          = cw.visitField(field.flags, field.getName(), descriptor,
                          signatureOf(field), value);
        if (fv == null)
          continue;
        writeFieldAnnotations(field, fv);
        writeRawAttributes(field, fv);
        fv.visitEnd();
      }
  }

  /** The value of a {@code ConstantValue} attribute, or null. */
  private static Object constantValue (Field field, ClassType ctype)
  {
    for (gnu.bytecode.Attribute attr = field.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (! attr.isSkipped() && attr instanceof ConstantValueAttr)
          return ((ConstantValueAttr) attr).getValue(ctype.constants);
      }
    return null;
  }

  /* ------------------------------------------------------------------ */
  /* Methods                                                            */
  /* ------------------------------------------------------------------ */

  private static void writeMethods (ClassType ctype, ClassWriter cw)
  {
    for (Method method = ctype.getMethods();  method != null;
         method = method.next)
      {
        MethodVisitor mv
          = cw.visitMethod(method.access_flags, method.getName(),
                           method.getSignature(), signatureOf(method),
                           exceptionsOf(method));
        if (mv == null)
          continue;

        // Parameter annotations must be visited before any code is.
        writeMethodAnnotations(method, mv);
        writeParameterAnnotations(method, mv);
        writeAnnotationDefault(method, mv);
        writeRawAttributes(method, mv);

        CodeAttr code = method.code;
        boolean hasBody = code != null
          && (method.access_flags & (Access.ABSTRACT | Access.NATIVE)) == 0;
        if (hasBody)
          new CodeTranslator(code, mv).translate();

        mv.visitEnd();
      }
  }

  private static String[] exceptionsOf (Method method)
  {
    ClassType[] exceptions = method.getExceptions();
    if (exceptions == null || exceptions.length == 0)
      return null;
    String[] names = new String[exceptions.length];
    for (int i = 0;  i < exceptions.length;  i++)
      names[i] = exceptions[i].getInternalName();
    return names;
  }

  private static void writeAnnotationDefault (Method method, MethodVisitor mv)
  {
    for (gnu.bytecode.Attribute attr = method.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof AnnotationDefaultAttr))
          continue;
        AnnotationVisitor av = mv.visitAnnotationDefault();
        if (av != null)
          {
            writeValue(av, null, ((AnnotationDefaultAttr) attr).value);
            av.visitEnd();
          }
      }
  }

  /* ------------------------------------------------------------------ */
  /* Attributes shared by class/field/method                            */
  /* ------------------------------------------------------------------ */

  /**
   * An attribute the emitter has no typed model for, re-emitted with no
   * body: the {@code Deprecated} and {@code Synthetic} markers.
   *
   * <p>JVMS 4.7.15 and 4.7.8 define both with {@code attribute_length} zero,
   * so they carry no bytes that could refer to the source constant pool.
   * Everything the model holds beyond that is either translated by this
   * class or refused by {@link #rawAttribute}; nothing is written with
   * content this emitter cannot re-index.
   */
  private static final class RawAttribute extends org.objectweb.asm.Attribute
  {
    private final byte[] data;
    private final boolean codeAttribute;

    RawAttribute (String name, byte[] data, boolean codeAttribute)
    {
      super (name);
      this.data = data;
      this.codeAttribute = codeAttribute;
    }

    public boolean isCodeAttribute () { return codeAttribute; }

    protected org.objectweb.asm.ByteVector write
      (ClassWriter classWriter, byte[] code, int codeLength,
       int maxStack, int maxLocals)
    {
      org.objectweb.asm.ByteVector out
        = new org.objectweb.asm.ByteVector (data.length);
      out.putByteArray (data, 0, data.length);
      return out;
    }
  }

  /** The attribute's content bytes, as its own {@code write} produces them. */
  private static byte[] serialized (gnu.bytecode.Attribute attr)
  {
    java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream ();
    try
      {
        attr.write (new java.io.DataOutputStream (out));
      }
    catch (java.io.IOException ex)
      {
        throw new ClassFormatError ("cannot serialize attribute "
                                    + attr.getName () + ": " + ex);
      }
    return out.toByteArray ();
  }

  /**
   * Wrap one uninterpreted attribute for re-emission.
   *
   * @return the attribute, if its body is empty and therefore free of
   *   constant-pool references
   * @throws ClassFormatError if the body is not empty: ASM would copy it
   *   verbatim into a class file whose constant pool is a different one, so
   *   the indices inside would name unrelated entries
   */
  private static RawAttribute rawAttribute (gnu.bytecode.Attribute attr,
                                            boolean codeAttribute)
  {
    byte[] data = serialized (attr);
    if (data.length != 0)
      throw new ClassFormatError
        ("attribute " + attr.getName () + " (" + data.length + " bytes)"
         + " cannot be re-emitted: its body may reference constant-pool"
         + " entries of the class it was read from");
    return new RawAttribute (attr.getName (), data, codeAttribute);
  }

  /** True for attributes that this emitter translates into ASM calls. */
  private static boolean emittedThroughAsmApi (gnu.bytecode.Attribute attr)
  {
    return attr instanceof SourceFileAttr
      || attr instanceof SourceDebugExtAttr
      || attr instanceof InnerClassesAttr
      || attr instanceof EnclosingMethodAttr
      || attr instanceof SignatureAttr
      || attr instanceof RuntimeAnnotationsAttr
      || attr instanceof RuntimeParameterAnnotationsAttr
      || attr instanceof AnnotationDefaultAttr
      || attr instanceof ConstantValueAttr
      || attr instanceof ExceptionsAttr
      || attr instanceof LineNumbersAttr
      || attr instanceof LocalVarsAttr
      || attr instanceof StackMapTableAttr;
  }

  /** True for attribute names that ASM emits itself from visited content. */
  private static boolean generatedByAsm (String name)
  {
    return "Code".equals (name)
      || "StackMapTable".equals (name)
      || "BootstrapMethods".equals (name);
  }

  private static boolean isRaw (gnu.bytecode.Attribute attr)
  {
    return ! attr.isSkipped ()
      && ! emittedThroughAsmApi (attr)
      && ! generatedByAsm (attr.getName ());
  }

  private static void writeRawClassAttributes (ClassType ctype, ClassWriter cw)
  {
    for (gnu.bytecode.Attribute attr = ctype.getAttributes ();  attr != null;
         attr = attr.getNext ())
      {
        if (isRaw (attr))
          cw.visitAttribute (rawAttribute (attr, false));
      }
  }

  private static void writeRawAttributes (AttrContainer container,
                                          FieldVisitor fv)
  {
    for (gnu.bytecode.Attribute attr = container.getAttributes ();
         attr != null;  attr = attr.getNext ())
      {
        if (isRaw (attr))
          fv.visitAttribute (rawAttribute (attr, false));
      }
  }

  private static void writeRawAttributes (AttrContainer container,
                                          MethodVisitor mv)
  {
    for (gnu.bytecode.Attribute attr = container.getAttributes ();
         attr != null;  attr = attr.getNext ())
      {
        if (isRaw (attr))
          mv.visitAttribute (rawAttribute (attr, false));
      }
  }

  /** Code-level attributes: ASM writes these inside the Code attribute. */
  private static void writeRawCodeAttributes (AttrContainer container,
                                              MethodVisitor mv)
  {
    for (gnu.bytecode.Attribute attr = container.getAttributes ();
         attr != null;  attr = attr.getNext ())
      {
        if (isRaw (attr))
          mv.visitAttribute (rawAttribute (attr, true));
      }
  }

  private static String signatureOf (AttrContainer container)
  {
    for (gnu.bytecode.Attribute attr = container.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (! attr.isSkipped() && attr instanceof SignatureAttr)
          return ((SignatureAttr) attr).getSignature();
      }
    return null;
  }

  private static void writeClassAnnotations (ClassType ctype, ClassWriter cw)
  {
    for (gnu.bytecode.Attribute attr = ctype.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof RuntimeAnnotationsAttr))
          continue;
        RuntimeAnnotationsAttr anns = (RuntimeAnnotationsAttr) attr;
        boolean visible = "RuntimeVisibleAnnotations".equals(anns.getName());
        for (int i = 0;  i < anns.numEntries;  i++)
          writeAnnotation(annotationVisitor(cw, anns.entries[i], visible),
                          anns.entries[i]);
      }
  }

  private static void writeFieldAnnotations (Field field, FieldVisitor fv)
  {
    for (gnu.bytecode.Attribute attr = field.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof RuntimeAnnotationsAttr))
          continue;
        RuntimeAnnotationsAttr anns = (RuntimeAnnotationsAttr) attr;
        boolean visible = "RuntimeVisibleAnnotations".equals(anns.getName());
        for (int i = 0;  i < anns.numEntries;  i++)
          writeAnnotation(annotationVisitor(fv, anns.entries[i], visible),
                          anns.entries[i]);
      }
  }

  private static void writeMethodAnnotations (Method method, MethodVisitor mv)
  {
    for (gnu.bytecode.Attribute attr = method.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped() || ! (attr instanceof RuntimeAnnotationsAttr))
          continue;
        RuntimeAnnotationsAttr anns = (RuntimeAnnotationsAttr) attr;
        boolean visible = "RuntimeVisibleAnnotations".equals(anns.getName());
        for (int i = 0;  i < anns.numEntries;  i++)
          writeAnnotation(annotationVisitor(mv, anns.entries[i], visible),
                          anns.entries[i]);
      }
  }

  private static void writeParameterAnnotations (Method method,
                                                 MethodVisitor mv)
  {
    for (gnu.bytecode.Attribute attr = method.getAttributes();  attr != null;
         attr = attr.getNext())
      {
        if (attr.isSkipped()
            || ! (attr instanceof RuntimeParameterAnnotationsAttr))
          continue;
        RuntimeParameterAnnotationsAttr anns
          = (RuntimeParameterAnnotationsAttr) attr;
        boolean visible
          = "RuntimeVisibleParameterAnnotations".equals(anns.getName());
        List<List<AnnotationEntry>> parameters = anns.getParameterEntries();
        if (parameters == null)
          continue;
        // MethodVisitor.visitAnnotableParameterCount: without this call ASM
        // assumes every parameter of the descriptor can be annotated, while
        // the attribute records the count the class file declared (which
        // excludes synthetic parameters).  State the declared count so the
        // written attribute keeps it.
        mv.visitAnnotableParameterCount(parameters.size(), visible);
        for (int p = 0;  p < parameters.size();  p++)
          {
            List<AnnotationEntry> entries = parameters.get(p);
            if (entries == null)
              continue;
            for (int i = 0;  i < entries.size();  i++)
              {
                AnnotationEntry entry = entries.get(i);
                String descriptor = descriptorOf(entry);
                if (descriptor == null)
                  continue;
                writeAnnotation(mv.visitParameterAnnotation(p, descriptor,
                                                            visible),
                                entry);
              }
          }
      }
  }

  /* ------------------------------------------------------------------ */
  /* Annotations                                                        */
  /* ------------------------------------------------------------------ */

  /** The annotation type's field descriptor, e.g. {@code Ljava/lang/Deprecated;}. */
  private static String descriptorOf (AnnotationEntry entry)
  {
    if (entry == null)
      throw new ClassFormatError ("null annotation entry");
    ClassType type = entry.getAnnotationType ();
    if (type == null)
      // The reader always fills this in from the annotation's UTF8
      // descriptor (see RuntimeAnnotationsAttr.readAnnotationEntry), and
      // the compiler always supplies a ClassType, so this is a broken model.
      throw new ClassFormatError ("annotation entry without a type");
    return type.getSignature ();
  }

  private static void writeAnnotation (AnnotationVisitor av,
                                       AnnotationEntry entry)
  {
    if (av == null || entry == null)
      return;
    Map<String, AnnotationEntry.Value> elements = entry.elementsValue;
    if (elements != null)
      {
        for (Map.Entry<String, AnnotationEntry.Value> e : elements.entrySet())
          writeValue(av, e.getKey(), e.getValue());
      }
    av.visitEnd();
  }

  private static AnnotationVisitor annotationVisitor (Object owner,
                                                      AnnotationEntry entry,
                                                      boolean visible)
  {
    String descriptor = descriptorOf(entry);
    if (descriptor == null)
      return null;
    if (owner instanceof ClassWriter)
      return ((ClassWriter) owner).visitAnnotation(descriptor, visible);
    if (owner instanceof FieldVisitor)
      return ((FieldVisitor) owner).visitAnnotation(descriptor, visible);
    if (owner instanceof MethodVisitor)
      return ((MethodVisitor) owner).visitAnnotation(descriptor, visible);
    return null;
  }

  private static void writeValue (AnnotationVisitor av, String name,
                                  AnnotationEntry.Value value)
  {
    if (value == null)
      return;
    Object raw = value.value;
    switch (value.kind)
      {
      case 'Z':
      case 'B':
      case 'C':
      case 'S':
      case 'I':
      case 'J':
      case 'F':
      case 'D':
      case 's':
        // ASM accepts the boxed form of every primitive constant, and a
        // String for 's'; no conversion is needed.
        av.visit(name, raw);
        break;
      case 'e':
        {
          String[] enumEntry = AnnotationEntry.decodeEnumEntry(raw);
          av.visitEnum(name, enumEntry[0], enumEntry[1]);
        }
        break;
      case 'c':
        av.visit(name, classTypeOf(raw));
        break;
      case '@':
        {
          AnnotationEntry nested = (AnnotationEntry) raw;
          AnnotationVisitor nestedVisitor
            = av.visitAnnotation(name, descriptorOf(nested));
          if (nestedVisitor != null)
            writeAnnotation(nestedVisitor, nested);
        }
        break;
      case '[':
        {
          AnnotationVisitor array = av.visitArray(name);
          if (array == null)
            break;
          List<AnnotationEntry.Value> values
            = (List<AnnotationEntry.Value>) raw;
          for (int i = 0;  i < values.size();  i++)
            writeValue(array, null, values.get(i));
          array.visitEnd();
        }
        break;
      default:
        throw new ClassFormatError
          ("unknown annotation element tag '" + value.kind + "'");
      }
  }

  /**
   * A class literal annotation value as an ASM {@link Type}.
   *
   * <p>The model stores it either as a resolved {@link gnu.bytecode.Type}
   * (compiler side) or as the UTF8 descriptor read from the class file
   * (reader side, see {@code RuntimeAnnotationsAttr.readAnnotationValue}
   * case {@code 'c'}).  Both are field descriptors such as
   * {@code Ljava/lang/String;} or {@code I}, which is exactly what
   * {@code org.objectweb.asm.Type.getType} parses.
   */
  private static Type classTypeOf (Object raw)
  {
    String signature;
    if (raw instanceof gnu.bytecode.Type)
      signature = ((gnu.bytecode.Type) raw).getSignature ();
    else if (raw instanceof String)
      signature = (String) raw;
    else
      throw new ClassFormatError ("bad class annotation value: " + raw);
    try
      {
        return Type.getType (signature);
      }
    catch (IllegalArgumentException ex)
      {
        throw new ClassFormatError
          ("bad class annotation descriptor: " + signature);
      }
  }

  /* ------------------------------------------------------------------ */
  /* Constant-pool helpers (the pool is a lookup table, not the output)  */
  /* ------------------------------------------------------------------ */

  private static CpoolEntry entry (ConstantPool constants, int index)
  {
    if (constants == null || index <= 0)
      return null;
    if (index > constants.getCount())
      return null;
    return constants.getPoolEntry(index);
  }

  private static String className (ConstantPool constants, int index)
  {
    CpoolEntry entry = entry(constants, index);
    if (entry == null)
      return null;
    if (entry instanceof CpoolClass)
      return ((CpoolClass) entry).getStringName();
    if (entry instanceof CpoolUtf8)
      return ((CpoolUtf8) entry).getString();
    return null;
  }

  private static String utf8 (ConstantPool constants, int index)
  {
    CpoolEntry entry = entry(constants, index);
    return entry instanceof CpoolUtf8 ? ((CpoolUtf8) entry).getString()
      : null;
  }

  /* ------------------------------------------------------------------ */
  /* Method code: replay CodeAttr's assembled instruction array          */
  /* ------------------------------------------------------------------ */

  /**
   * Decodes the byte array that {@link CodeAttr} assembled and replays it
   * into a {@link MethodVisitor}.
   *
   * <p>{@code CodeAttr} remains the assembler: it owns branch shortening,
   * local-slot allocation, the exception table and the modern exit-code
   * form of finally blocks.  Its output is a plain JVM instruction stream,
   * which is what this class walks.  Everything that a class file needs and
   * an instruction stream does not carry - the constant pool, the
   * {@code Code} attribute framing, stack-map frames - is left to ASM.
   *
   * <p>Legacy {@code jsr}/{@code ret} subroutines are not replayed: class
   * file version 50 and later forbid them, and CodeAttr no longer emits
   * them.  Encountering one is an UnsupportedOperationException.
   */
  static final class CodeTranslator implements Opcodes
  {
    /* ASM's Opcodes interface intentionally omits the opcodes it never needs
     * to name: the wide forms, the "_w" branches and the ldc_w pair.  The
     * JVMS values are given here so the decoder stays a straight opcode
     * switch. */
    private static final int LDC_W = 19;
    private static final int LDC2_W = 20;
    private static final int WIDE = 196;
    private static final int GOTO_W = 200;
    private static final int JSR_W = 201;

    /* First opcode of the short-form load and store groups (26, 59). */
    private static final int FIRST_SHORT_LOAD = 26;
    private static final int FIRST_SHORT_STORE = 59;

    private final CodeAttr code;
    private final MethodVisitor mv;
    private final ConstantPool constants;
    private final byte[] bytes;
    private final int length;

    /** Offsets that need an ASM label. */
    private final java.util.BitSet labelOffsets = new java.util.BitSet();
    private final Map<Integer, Label> labels = new HashMap<Integer, Label>();

    /** pc to source line, from the LineNumberTable. */
    private final Map<Integer, Integer> lineNumbers
      = new HashMap<Integer, Integer>();

    /** pc to the stack map frame CodeAttr computed for it. */
    private final Map<Integer, StackMapFrame> stackMapFrames
      = new HashMap<Integer, StackMapFrame>();

    private static final Object[] NO_SLOTS = new Object[0];

    CodeTranslator (CodeAttr code, MethodVisitor mv)
    {
      this.code = code;
      this.mv = mv;
      this.constants = code.getConstants();
      this.bytes = code.getCode();
      this.length = code.getCodeLength();
    }

    void translate ()
    {
      mv.visitCode();

      collectLabels();
      collectLineNumbers();
      collectStackMapFrames();

      writeExceptionTable();
      writeInstructions();
      writeLocalVariables();
      writeRawCodeAttributes(code, mv);

      mv.visitMaxs(code.getMaxStack(), code.getMaxLocals());
    }

    /* -------------------------------------------------------------- */
    /* Labels                                                         */
    /* -------------------------------------------------------------- */

    private Label labelAt (int offset)
    {
      Integer key = Integer.valueOf(offset);
      Label label = labels.get(key);
      if (label == null)
        {
          label = new Label();
          labels.put(key, label);
        }
      return label;
    }

    private void noteLabel (int offset)
    {
      if (offset >= 0 && offset <= length)
        labelOffsets.set(offset);
    }

    /**
     * Mark every offset that a branch, a switch, the exception table or a
     * local-variable range points at.  Doing this up front means a backward
     * branch target already exists when the instruction stream reaches it,
     * so no label is ever created after its position was passed.
     */
    private void collectLabels ()
    {
      noteLabel(0);
      noteLabel(length);

      short[] table = code.exception_table;
      for (int i = 0;  i < code.exception_table_length;  i++)
        {
          noteLabel(table[4 * i] & 0xFFFF);
          noteLabel(table[4 * i + 1] & 0xFFFF);
          noteLabel(table[4 * i + 2] & 0xFFFF);
        }

      int pc = 0;
      while (pc < length)
        {
          int op = bytes[pc] & 0xFF;
          switch (op)
            {
            case 16:                    // bipush
            case 18:                    // ldc
            case 21: case 22: case 23: case 24: case 25:   // ?load
            case 54: case 55: case 56: case 57: case 58:   // ?store
            case 169:                   // ret
            case 188:                   // newarray
              pc += 2;
              break;
            case 17:                    // sipush
            case 19:                    // ldc_w
            case 20:                    // ldc2_w
            case 132:                   // iinc
            case 178: case 179: case 180: case 181:   // field access
            case 187:                   // new
            case 189:                   // anewarray
            case 192: case 193:         // checkcast, instanceof
              pc += 3;
              break;
            case 153: case 154: case 155: case 156: case 157: case 158:
            case 159: case 160: case 161: case 162: case 163: case 164:
            case 165: case 166: case 167: case 168:
            case 198: case 199:         // ifnull, ifnonnull
              noteLabel(pc + s2(bytes, pc + 1));
              pc += 3;
              break;
            case 170:                   // tableswitch
              {
                int p = (pc + 4) & ~3;
                noteLabel(pc + s4(bytes, p));
                int low = s4(bytes, p + 4);
                int high = s4(bytes, p + 8);
                int count = high - low + 1;
                for (int i = 0;  i < count;  i++)
                  noteLabel(pc + s4(bytes, p + 12 + 4 * i));
                pc = p + 12 + 4 * count;
              }
              break;
            case 171:                   // lookupswitch
              {
                int p = (pc + 4) & ~3;
                noteLabel(pc + s4(bytes, p));
                int pairs = s4(bytes, p + 4);
                for (int i = 0;  i < pairs;  i++)
                  noteLabel(pc + s4(bytes, p + 12 + 8 * i));
                pc = p + 8 + 8 * pairs;
              }
              break;
            case 182: case 183: case 184:           // invokevirtual/special/static
              pc += 3;
              break;
            case 185: case 186:                     // invokeinterface, invokedynamic
              pc += 5;
              break;
            case 196:                               // wide
              pc += (bytes[pc + 1] & 0xFF) == 132 ? 6 : 4;
              break;
            case 197:                               // multianewarray
              pc += 4;
              break;
            case 200: case 201:                    // goto_w, jsr_w
              noteLabel(pc + s4(bytes, pc + 1));
              pc += 5;
              break;
            default:
              pc += 1;
              break;
            }
        }

      if (code.locals != null)
        {
          VarEnumerator vars = code.locals.allVars();
          Variable var;
          while ((var = vars.nextVar()) != null)
            {
              if (! var.shouldEmit())
                continue;
              Scope scope = var.getScope();
              if (scope == null || scope.start == null || scope.end == null)
                continue;
              noteLabel(scope.start.position);
              noteLabel(scope.end.position);
            }
        }
    }

    private void collectLineNumbers ()
    {
      if (code.lines == null)
        return;
      LineNumbersAttr lines = code.lines;
      short[] table = lines.linenumber_table;
      for (int i = 0;  i < lines.linenumber_count;  i++)
        {
          int pc = table[2 * i] & 0xFFFF;
          int line = table[2 * i + 1] & 0xFFFF;
          if (! lineNumbers.containsKey(Integer.valueOf(pc)))
            {
              lineNumbers.put(Integer.valueOf(pc), Integer.valueOf(line));
              noteLabel(pc);
            }
        }
    }

    /* -------------------------------------------------------------- */
    /* Stack map frames                                               */
    /* -------------------------------------------------------------- */

    /** One frame: the local slots and the operand stack, in ASM form. */
    private static final class StackMapFrame
    {
      final Object[] locals;
      final Object[] stack;

      StackMapFrame (Object[] locals, Object[] stack)
        {
          this.locals = locals;
          this.stack = stack;
        }
    }

    /** Cursor over the encoded StackMapTable attribute. */
    private static final class FrameCursor
    {
      final byte[] data;
      int pos;

      FrameCursor (byte[] data, int pos)
        {
          this.data = data;
          this.pos = pos;
        }

      int u1 () { return data[pos++] & 0xFF; }

      int u2 ()
        {
          int value = ((data[pos] & 0xFF) << 8) | (data[pos + 1] & 0xFF);
          pos += 2;
          return value;
        }
    }

    /**
     * Decode the StackMapTable that {@link CodeAttr} built.
     *
     * <p>The attribute is already in class-file encoding - it is the exact
     * byte sequence the previous serializer copied into the class file - so
     * this is a plain JVMS 4.7.4 read: entries run in increasing offset,
     * each described relative to the one before.  Every entry becomes one
     * {@code visitFrame}, with the local and stack lists decoded into ASM's
     * API form so that the table can be written back with the original
     * offsets and the original frame contents.
     *
     * <p>Doing this instead of {@code COMPUTE_FRAMES} matters: the frames
     * then come from CodeAttr's own type model, which knows the superclasses
     * of classes that are being generated in the same compilation.  ASM's
     * computation would have to guess those, and a guess that is too wide
     * ({@code Object}) is rejected by the verifier at the point where the
     * value is used.
     *
     * <p>The frames are visited in compressed form ({@code F_FULL},
     * {@code F_APPEND}, {@code F_CHOP}, {@code F_SAME}, {@code F_SAME1}), the
     * form MethodVisitor prescribes for a translation that already knows the
     * frame contents: it is the same form ClassReader produces, and the first
     * entry then takes its absolute offset from the current code position.
     * Everything else follows JVMS 4.7.4: locals and stack use the API form
     * (a long or double is one element, an uninitialized value is a
     * {@link Label} naming the {@code new} instruction that created it), and
     * the entries are visited in increasing offset order, each between the
     * {@code visitLabel} of that offset and the instruction there.
     *
     * <p>An entry at offset 0 is kept, not dropped: CodeAttr emits one when a
     * branch targets the first instruction (a loop back edge to offset 0 is
     * legal), and the verifier wants a stack map frame at every branch target
     * that the attribute describes - a missing entry there is a VerifyError
     * ("Expecting a stackmap frame at branch target 0"), not an implicit
     * parameter frame.
     */
    private void collectStackMapFrames ()
    {
      StackMapTableAttr attr = code.stackMap;
      if (attr == null || attr.data == null || attr.dataLength < 3)
        return;
      Method method = code.getMethod();

      FrameCursor cursor = new FrameCursor(attr.data, 2);
      Object[] locals = initialLocals(method);
      initialFrameLocals = locals;
      Object[] stack = NO_SLOTS;
      int offset = -1;
      for (int entry = 0;  entry < attr.numEntries;  entry++)
        {
          int type = cursor.u1();
          int delta;
          if (type <= 63)                       // same_frame
            {
              delta = type;
              stack = NO_SLOTS;
            }
          else if (type <= 127)                 // same_locals_1_stack_item
            {
              delta = type - 64;
              stack = new Object[] { readVerificationType(cursor) };
            }
          else if (type == 247)                 // ..._extended
            {
              delta = cursor.u2();
              stack = new Object[] { readVerificationType(cursor) };
            }
          else if (type >= 248 && type <= 250)  // chop_frame
            {
              delta = cursor.u2();
              locals = truncateLocals(locals, 251 - type);
              stack = NO_SLOTS;
            }
          else if (type == 251)                 // same_frame_extended
            {
              delta = cursor.u2();
              stack = NO_SLOTS;
            }
          else if (type >= 252 && type <= 254)  // append_frame
            {
              delta = cursor.u2();
              locals = appendLocals(locals, cursor, type - 251);
              stack = NO_SLOTS;
            }
          else if (type == 255)                 // full_frame
            {
              delta = cursor.u2();
              locals = readTypes(cursor, cursor.u2());
              stack = readTypes(cursor, cursor.u2());
            }
          else
            throw new ClassFormatError("bad stack map frame type " + type);

          offset = offset + delta + 1;
          noteLabel(offset);
          stackMapFrames.put(Integer.valueOf(offset),
                             new StackMapFrame(locals, stack));
        }
    }

    private Object[] initialLocals (Method method)
    {
      boolean isStatic = (method.access_flags & Access.STATIC) != 0;
      gnu.bytecode.Type[] args = method.arg_types;
      int count = (args == null ? 0 : args.length) + (isStatic ? 0 : 1);
      Object[] locals = new Object[count];
      int next = 0;
      if (! isStatic)
        {
          ClassType owner = method.getDeclaringClass();
          if ("<init>".equals(method.getName())
              && ! "java.lang.Object".equals(owner.getName()))
            locals[next++] = Opcodes.UNINITIALIZED_THIS;
          else
            locals[next++] = owner.getInternalName();
        }
      for (int i = 0;  args != null && i < args.length;  i++)
        locals[next++] = frameObject(args[i]);
      return locals;
    }

    private Object frameObject (gnu.bytecode.Type type)
    {
      if (type == null)
        return Opcodes.TOP;
      if (type instanceof UninitializedType)
        {
          gnu.bytecode.Label created = ((UninitializedType) type).label;
          if (created == null)
            return Opcodes.UNINITIALIZED_THIS;
          noteLabel(created.position);
          return labelAt(created.position);
        }
      if (type == gnu.bytecode.Type.nullType)
        return Opcodes.NULL;
      gnu.bytecode.Type raw = type.getRawType();
      if (raw instanceof PrimType)
        {
          switch (raw.getSignature().charAt(0))
            {
            case 'J':  return Opcodes.LONG;
            case 'F':  return Opcodes.FLOAT;
            case 'D':  return Opcodes.DOUBLE;
            case 'V':  return Opcodes.TOP;
            default:   return Opcodes.INTEGER;   // Z B C S I
            }
        }
      if (raw instanceof ObjectType)
        return ((ObjectType) raw).getInternalName();
      // Every type that can appear here is a PrimType or an ObjectType
      // (ClassType and ArrayType are ObjectTypes).  There is no way to
      // encode anything else as a verification_type_info, and substituting
      // TOP would only move the failure to the verifier, so refuse.
      throw new ClassFormatError
        ("cannot encode " + type + " in a stack map frame");
    }

    private Object readVerificationType (FrameCursor cursor)
    {
      int tag = cursor.u1();
      switch (tag)
        {
        case 0:  return Opcodes.TOP;
        case 1:  return Opcodes.INTEGER;
        case 2:  return Opcodes.FLOAT;
        case 3:  return Opcodes.DOUBLE;
        case 4:  return Opcodes.LONG;
        case 5:  return Opcodes.NULL;
        case 6:  return Opcodes.UNINITIALIZED_THIS;
        case 7:  return classNameAt(constants, cursor.u2());
        case 8:
          {
            int created = cursor.u2();
            noteLabel(created);
            return labelAt(created);
          }
        default:
          throw new ClassFormatError("bad verification type tag " + tag);
        }
    }

    private Object[] readTypes (FrameCursor cursor, int count)
    {
      Object[] types = count == 0 ? NO_SLOTS : new Object[count];
      for (int i = 0;  i < count;  i++)
        types[i] = readVerificationType(cursor);
      return types;
    }

    private static Object[] truncateLocals (Object[] locals, int remove)
    {
      int keep = locals.length - remove;
      if (keep <= 0)
        return NO_SLOTS;
      Object[] shorter = new Object[keep];
      System.arraycopy(locals, 0, shorter, 0, keep);
      return shorter;
    }

    private Object[] appendLocals (Object[] locals, FrameCursor cursor,
                                   int count)
    {
      Object[] longer = new Object[locals.length + count];
      System.arraycopy(locals, 0, longer, 0, locals.length);
      for (int i = 0;  i < count;  i++)
        longer[locals.length + i] = readVerificationType(cursor);
      return longer;
    }

    private void visitLabelAt (int pc)
    {
      if (! labelOffsets.get(pc))
        return;
      Label label = labelAt(pc);
      mv.visitLabel(label);
      StackMapFrame frame = stackMapFrames.get(Integer.valueOf(pc));
      if (frame != null)
        visitStackMapFrame(frame);
      Integer line = lineNumbers.get(Integer.valueOf(pc));
      if (line != null)
        mv.visitLineNumber(line.intValue(), label);
    }

    /** Locals of the frame most recently visited, in ASM API form. */
    private Object[] lastFrameLocals;
    private boolean sawFrame;

    /** Locals at offset 0, decoded from the method descriptor. */
    private Object[] initialFrameLocals;

    /**
     * Replay one decoded frame in compressed form.
     *
     * <p>The type is derived from the difference to the previous frame, which
     * is exactly what the compressed encoding describes.  For the first entry
     * the offset delta is the absolute offset (JVMS 4.7.4), so a frame holding
     * just the parameter slots is a {@code F_SAME} there - the same encoding
     * CodeAttr itself produced for a branch target at offset 0 - and anything
     * else is an {@code F_FULL}.
     */
    private void visitStackMapFrame (StackMapFrame frame)
    {
      Object[] locals = frame.locals;
      Object[] stack = frame.stack;
      if (! sawFrame)
        {
          if (stack.length == 0 && initialFrameLocals != null
              && java.util.Arrays.equals(locals, initialFrameLocals))
            mv.visitFrame(Opcodes.F_SAME, 0, null, 0, null);
          else
            mv.visitFrame(Opcodes.F_FULL, locals.length, locals,
                          stack.length, stack);
          sawFrame = true;
          lastFrameLocals = locals;
          return;
        }

      int localDelta = locals.length - lastFrameLocals.length;
      if (java.util.Arrays.equals(locals, lastFrameLocals))
        {
          if (stack.length == 0)
            mv.visitFrame(Opcodes.F_SAME, 0, null, 0, null);
          else if (stack.length == 1)
            mv.visitFrame(Opcodes.F_SAME1, 0, null, 1, stack);
          else
            mv.visitFrame(Opcodes.F_FULL, locals.length, locals,
                          stack.length, stack);
        }
      else if (stack.length == 0 && localDelta > 0 && localDelta <= 3
               && samePrefix(locals, lastFrameLocals))
        {
          Object[] added = new Object[localDelta];
          System.arraycopy(locals, lastFrameLocals.length, added, 0,
                           localDelta);
          mv.visitFrame(Opcodes.F_APPEND, localDelta, added, 0, null);
        }
      else if (stack.length == 0 && localDelta < 0 && localDelta >= -3
               && samePrefix(lastFrameLocals, locals))
        mv.visitFrame(Opcodes.F_CHOP, -localDelta, null, 0, null);
      else
        mv.visitFrame(Opcodes.F_FULL, locals.length, locals,
                      stack.length, stack);
      lastFrameLocals = locals;
    }

    /** True if {@code shorter} is a prefix of {@code longer}. */
    private static boolean samePrefix (Object[] longer, Object[] shorter)
    {
      for (int i = 0;  i < shorter.length;  i++)
        {
          Object a = longer[i];
          Object b = shorter[i];
          if (! (a == null ? b == null : a.equals(b)))
            return false;
        }
      return true;
    }

    /* -------------------------------------------------------------- */
    /* Exception table                                                */
    /* -------------------------------------------------------------- */

    private void writeExceptionTable ()
    {
      short[] table = code.exception_table;
      for (int i = 0;  i < code.exception_table_length;  i++)
        {
          int start = table[4 * i] & 0xFFFF;
          int end = table[4 * i + 1] & 0xFFFF;
          int handler = table[4 * i + 2] & 0xFFFF;
          int catchType = table[4 * i + 3] & 0xFFFF;
          String type = null;
          if (catchType != 0)
            {
              CpoolEntry entry = constants.getPoolEntry(catchType);
              if (entry instanceof CpoolClass)
                type = ((CpoolClass) entry).getStringName();
              else
                throw new ClassFormatError
                  ("invalid exception catch type #" + catchType);
            }
          mv.visitTryCatchBlock(labelAt(start), labelAt(end),
                                labelAt(handler), type);
        }
    }

    /* -------------------------------------------------------------- */
    /* Instruction stream                                             */
    /* -------------------------------------------------------------- */

    private void writeInstructions ()
    {
      int pc = 0;
      while (pc < length)
        {
          visitLabelAt(pc);
          int next = writeInstruction(pc);
          if (next <= pc)
            throw new ClassFormatError("instruction at " + pc
                                       + " does not advance");
          pc = next;
        }
      if (length > 0)
        visitLabelAt(length);       // offset 0 was already visited above
    }

    private int writeInstruction (int pc)
    {
      int op = bytes[pc] & 0xFF;
      if (isSimpleOpcode(op))
        {
          mv.visitInsn(op);
          return pc + 1;
        }
      // The short forms iload_0 .. aload_3 (26-45) and istore_0 .. astore_3
      // (59-78) are not named by ASM's Opcodes: they are four-opcode groups
      // in which the local slot is encoded in the opcode itself.
      if (op >= FIRST_SHORT_LOAD && op <= FIRST_SHORT_LOAD + 19)
        {
          mv.visitVarInsn(ILOAD + (op - FIRST_SHORT_LOAD) / 4,
                          (op - FIRST_SHORT_LOAD) % 4);
          return pc + 1;
        }
      if (op >= FIRST_SHORT_STORE && op <= FIRST_SHORT_STORE + 19)
        {
          mv.visitVarInsn(ISTORE + (op - FIRST_SHORT_STORE) / 4,
                          (op - FIRST_SHORT_STORE) % 4);
          return pc + 1;
        }
      switch (op)
        {
        case BIPUSH:
          mv.visitIntInsn(BIPUSH, bytes[pc + 1]);
          return pc + 2;

        case SIPUSH:
          mv.visitIntInsn(SIPUSH, s2(bytes, pc + 1));
          return pc + 3;

        case LDC:
          mv.visitLdcInsn(ldcValue(bytes[pc + 1] & 0xFF));
          return pc + 2;

        case LDC_W:
        case LDC2_W:
          mv.visitLdcInsn(ldcValue(u2(bytes, pc + 1)));
          return pc + 3;

        case ILOAD: case LLOAD: case FLOAD: case DLOAD: case ALOAD:
        case ISTORE: case LSTORE: case FSTORE: case DSTORE: case ASTORE:
          mv.visitVarInsn(op, bytes[pc + 1] & 0xFF);
          return pc + 2;

        case IINC:
          mv.visitIincInsn(bytes[pc + 1] & 0xFF, bytes[pc + 2]);
          return pc + 3;

        case IFEQ: case IFNE: case IFLT: case IFGE: case IFGT: case IFLE:
        case IF_ICMPEQ: case IF_ICMPNE: case IF_ICMPLT: case IF_ICMPGE:
        case IF_ICMPGT: case IF_ICMPLE:
        case IF_ACMPEQ: case IF_ACMPNE:
        case IFNULL: case IFNONNULL:
          mv.visitJumpInsn(op, labelAt(pc + s2(bytes, pc + 1)));
          return pc + 3;

        case GOTO:
          mv.visitJumpInsn(GOTO, labelAt(pc + s2(bytes, pc + 1)));
          return pc + 3;

        case JSR:
        case RET:
          throw new UnsupportedOperationException
            ("legacy jsr/ret subroutine at offset " + pc
             + ": this tree emits class files of version 50 and later,"
             + " where subroutines are no longer allowed");

        case TABLESWITCH:
          {
            int p = (pc + 4) & ~3;
            int dflt = pc + s4(bytes, p);
            int low = s4(bytes, p + 4);
            int high = s4(bytes, p + 8);
            int count = high - low + 1;
            Label[] targets = new Label[count];
            for (int i = 0;  i < count;  i++)
              targets[i] = labelAt(pc + s4(bytes, p + 12 + 4 * i));
            mv.visitTableSwitchInsn(low, high, labelAt(dflt), targets);
            return p + 12 + 4 * count;
          }

        case LOOKUPSWITCH:
          {
            int p = (pc + 4) & ~3;
            int dflt = pc + s4(bytes, p);
            int pairs = s4(bytes, p + 4);
            int[] keys = new int[pairs];
            Label[] targets = new Label[pairs];
            for (int i = 0;  i < pairs;  i++)
              {
                keys[i] = s4(bytes, p + 8 + 8 * i);
                targets[i] = labelAt(pc + s4(bytes, p + 12 + 8 * i));
              }
            mv.visitLookupSwitchInsn(labelAt(dflt), keys, targets);
            return p + 8 + 8 * pairs;
          }

        case IRETURN: case LRETURN: case FRETURN: case DRETURN:
        case ARETURN: case RETURN:
          mv.visitInsn(op);
          return pc + 1;

        case GETSTATIC: case PUTSTATIC: case GETFIELD: case PUTFIELD:
          {
            int index = u2(bytes, pc + 1);
            CpoolRef ref = fieldRef(index);
            mv.visitFieldInsn(op, ref.clas.getStringName(),
                              ref.getNameAndType().getName().getString(),
                              ref.getNameAndType().getType().getString());
            return pc + 3;
          }

        case INVOKEVIRTUAL: case INVOKESPECIAL: case INVOKESTATIC:
          {
            int index = u2(bytes, pc + 1);
            CpoolRef ref = methodRef(index);
            mv.visitMethodInsn(op, ref.clas.getStringName(),
                               ref.getNameAndType().getName().getString(),
                               ref.getNameAndType().getType().getString(),
                               ref.tag == ConstantPool.INTERFACE_METHODREF);
            return pc + 3;
          }

        case INVOKEINTERFACE:
          {
            int index = u2(bytes, pc + 1);
            CpoolRef ref = methodRef(index);
            mv.visitMethodInsn(INVOKEINTERFACE, ref.clas.getStringName(),
                               ref.getNameAndType().getName().getString(),
                               ref.getNameAndType().getType().getString(),
                               true);
            return pc + 5;
          }

        case INVOKEDYNAMIC:
          // JVMS 6.5: the instruction names a CONSTANT_InvokeDynamic entry,
          // and the call site itself is described by the class's
          // BootstrapMethods attribute (JVMS 4.7.23) - the bootstrap method
          // handle plus its static arguments.  gnu.bytecode models the
          // constant (CpoolInvokeDynamic: bootstrap method index and a
          // name-and-type) but not BootstrapMethods, and CodeAttr has no
          // form that emits this opcode, so a call site cannot be expressed.
          throw new UnsupportedOperationException
            ("invokedynamic at offset " + pc
             + ": the BootstrapMethods attribute is not modelled by"
             + " gnu.bytecode");

        case NEW:
          mv.visitTypeInsn(NEW, classNameAt(constants, u2(bytes, pc + 1)));
          return pc + 3;

        case NEWARRAY:
          mv.visitIntInsn(NEWARRAY, bytes[pc + 1] & 0xFF);
          return pc + 2;

        case ANEWARRAY:
          mv.visitTypeInsn(ANEWARRAY, classNameAt(constants, u2(bytes, pc + 1)));
          return pc + 3;

        case CHECKCAST:
          mv.visitTypeInsn(CHECKCAST, classNameAt(constants, u2(bytes, pc + 1)));
          return pc + 3;

        case INSTANCEOF:
          mv.visitTypeInsn(INSTANCEOF, classNameAt(constants, u2(bytes, pc + 1)));
          return pc + 3;

        case WIDE:
          {
            int sub = bytes[pc + 1] & 0xFF;
            if (sub == IINC)
              {
                mv.visitIincInsn(u2(bytes, pc + 2), s2(bytes, pc + 4));
                return pc + 6;
              }
            mv.visitVarInsn(sub, u2(bytes, pc + 2));
            return pc + 4;
          }

        case MULTIANEWARRAY:
          mv.visitMultiANewArrayInsn
            (classNameAt(constants, u2(bytes, pc + 1)), bytes[pc + 3] & 0xFF);
          return pc + 4;

        case GOTO_W:
          mv.visitJumpInsn(GOTO, labelAt(pc + s4(bytes, pc + 1)));
          return pc + 5;

        case JSR_W:
          throw new UnsupportedOperationException
            ("legacy jsr_w subroutine at offset " + pc
             + ": this tree emits class files of version 50 and later,"
             + " where subroutines are no longer allowed");

        default:
          throw new ClassFormatError("unknown opcode " + op
                                     + " at offset " + pc);
        }
      }

    /**
     * True for the operand-less opcodes, which map one-to-one onto
     * {@code visitInsn}:
     * {@code nop..dconst_1}, array loads, array stores, stack shuffles,
     * arithmetic and conversions, returns, {@code arraylength},
     * {@code athrow}, {@code monitorenter}, {@code monitorexit}.
     */
    private static boolean isSimpleOpcode (int op)
    {
      return (op >= 0   && op <= 15)      // nop .. dconst_1
        || (op >= 46  && op <= 53)        // iaload .. saload
        || (op >= 79  && op <= 95)        // iastore .. swap
        || (op >= 96  && op <= 131)       // iadd .. lxor
        || (op >= 133 && op <= 152)       // i2l .. i2s
        || (op >= 172 && op <= 177)       // ireturn .. return
        || op == 190 || op == 191         // arraylength, athrow
        || op == 194 || op == 195;        // monitorenter, monitorexit
    }

    /* -------------------------------------------------------------- */
    /* Local variable table                                           */
    /* -------------------------------------------------------------- */

    private void writeLocalVariables ()
    {
      if (code.locals == null)
        return;
      VarEnumerator vars = code.locals.allVars();
      Variable var;
      while ((var = vars.nextVar()) != null)
        {
          if (! var.shouldEmit())
            continue;
          Scope scope = var.getScope();
          if (scope == null || scope.start == null || scope.end == null)
            continue;
          int start = scope.start.position;
          int end = scope.end.position;
          if (start < 0 || end <= start || start > length)
            continue;
          if (end > length)
            end = length;
          mv.visitLocalVariable(var.getName(),
                                var.getType().getSignature(), null,
                                labelAt(start), labelAt(end), var.offset);
        }
    }

    /* -------------------------------------------------------------- */
    /* Operand decoding                                               */
    /* -------------------------------------------------------------- */

    private Object ldcValue (int index)
    {
      CpoolEntry entry = constants.getPoolEntry(index);
      if (entry == null)
        throw new ClassFormatError("invalid constant pool index " + index);
      switch (entry.getTag())
        {
        case ConstantPool.INTEGER:
          return Integer.valueOf(((CpoolValue1) entry).getValue());
        case ConstantPool.FLOAT:
          return Float.valueOf
            (Float.intBitsToFloat(((CpoolValue1) entry).getValue()));
        case ConstantPool.LONG:
          return Long.valueOf(((CpoolValue2) entry).getValue());
        case ConstantPool.DOUBLE:
          return Double.valueOf
            (Double.longBitsToDouble(((CpoolValue2) entry).getValue()));
        case ConstantPool.STRING:
          return ((CpoolString) entry).getString().getString();
        case ConstantPool.CLASS:
          {
            String name = ((CpoolClass) entry).getStringName();
            if (name.length() > 0 && name.charAt(0) == '[')
              return Type.getType(name);
            return Type.getObjectType(name);
          }
        case ConstantPool.METHOD_HANDLE:
          {
            CpoolMethodHandle mh = (CpoolMethodHandle) entry;
            CpoolRef ref = mh.reference;
            return new Handle(mh.kind, ref.clas.getStringName(),
                              ref.getNameAndType().getName().getString(),
                              ref.getNameAndType().getType().getString(),
                              ref.tag == ConstantPool.INTERFACE_METHODREF);
          }
        case ConstantPool.METHOD_TYPE:
          return Type.getMethodType
            (((CpoolMethodType) entry).descriptor.getString());
        default:
          throw new ClassFormatError("invalid ldc constant tag "
                                     + entry.getTag());
        }
    }

    private CpoolRef methodRef (int index)
    {
      CpoolEntry entry = constants.getPoolEntry(index);
      if (! (entry instanceof CpoolRef))
        throw new ClassFormatError("expected method reference at #" + index);
      return (CpoolRef) entry;
    }

    private CpoolRef fieldRef (int index)
    {
      CpoolEntry entry = constants.getPoolEntry(index);
      if (! (entry instanceof CpoolRef))
        throw new ClassFormatError("expected field reference at #" + index);
      return (CpoolRef) entry;
    }

    private String classNameAt (ConstantPool constants, int index)
    {
      CpoolEntry entry = constants.getPoolEntry(index);
      if (entry instanceof CpoolClass)
        return ((CpoolClass) entry).getStringName();
      throw new ClassFormatError("expected class constant at #" + index);
    }

    /* -------------------------------------------------------------- */
    /* Small readers                                                  */
    /* -------------------------------------------------------------- */

    private static int u2 (byte[] data, int offset)
    {
      return ((data[offset] & 0xFF) << 8) | (data[offset + 1] & 0xFF);
    }

    private static int s2 (byte[] data, int offset)
    {
      return (short) u2(data, offset);
    }

    private static int s4 (byte[] data, int offset)
    {
      return ((data[offset] & 0xFF) << 24)
        | ((data[offset + 1] & 0xFF) << 16)
        | ((data[offset + 2] & 0xFF) << 8)
        | (data[offset + 3] & 0xFF);
    }
  }
}
