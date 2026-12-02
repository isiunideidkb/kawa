// Copyright (c) 2014  Per M.A. Bothner.
// This is free software;  for terms and warranty disclaimer see ./COPYING.

package gnu.bytecode;
/** A CONSTANT_InvokeDynamic entry in the constant pool. */

public class CpoolInvokeDynamic extends CpoolEntry {
    int bootstrapMethodIndex;
    CpoolNameAndType nameAndType;

    public CpoolInvokeDynamic() {
    }

    public int getTag() { return ConstantPool.INVOKE_DYNAMIC; }

    public void print (ClassTypeWriter dst, int verbosity) {
	if (verbosity > 0) {
	    dst.print("InvokeDynamic ");
	    //if (verbosity == 2)
	    //dst.printOptionalIndex(str);
	}
	dst.print("bootstrap_method: #");
	dst.print(bootstrapMethodIndex);
	dst.print(' ');
	nameAndType.print(dst, 0);
    }
}

