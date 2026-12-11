package org.angelauramc.amethyst.ios;

import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassTransform;
import java.lang.classfile.CodeBuilder;
import java.lang.classfile.CodeModel;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.security.ProtectionDomain;

public final class IosWindowAgent {
    private IosWindowAgent() {}

    public static void premain(String args, Instrumentation instrumentation) {
        instrumentation.addTransformer(new ClassFileTransformer() {
            @Override
            public byte[] transform(ClassLoader loader, String name, Class<?> redefined,
                                    ProtectionDomain domain, byte[] bytes) {
                if (!"com/mojang/blaze3d/platform/MacosUtil".equals(name)) {
                    return null;
                }

                var classFile = ClassFile.of();
                var model = classFile.parse(bytes);
                var transform = ClassTransform.transformingMethods(
                    method -> method.methodName().equalsString("disableCloseWindowMenuItem")
                        && method.methodType().equalsString("()V"),
                    (builder, element) -> {
                        if (element instanceof CodeModel) {
                            builder.withCode(CodeBuilder::return_);
                        } else {
                            builder.with(element);
                        }
                    });
                byte[] patched = classFile.transformClass(model, transform);
                System.out.println("[iOS Window] Skipped the AppKit Close Window menu action");
                return patched;
            }
        });
    }
}
