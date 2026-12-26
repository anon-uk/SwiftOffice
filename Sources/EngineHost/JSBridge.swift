import Foundation
import JavaScriptCore

extension JSContext {
    /// Copies bytes into a new Uint8Array owned by the JS garbage collector.
    func uint8Array(_ data: Data) -> JSValue {
        let buf = UnsafeMutableRawPointer.allocate(byteCount: max(data.count, 1), alignment: 16)
        data.withUnsafeBytes { if let b = $0.baseAddress { buf.copyMemory(from: b, byteCount: data.count) } }
        let ref = JSObjectMakeTypedArrayWithBytesNoCopy(
            jsGlobalContextRef, kJSTypedArrayTypeUint8Array, buf, data.count,
            { p, _ in p?.deallocate() }, nil, nil)
        return JSValue(jsValueRef: ref, in: self)
    }
}

extension JSValue {
    /// Copies the contents of a typed array or ArrayBuffer.
    public var bytes: Data? {
        let c = context.jsGlobalContextRef, ref = jsValueRef
        let kind = JSValueGetTypedArrayType(c, ref, nil)
        guard kind != kJSTypedArrayTypeNone, let obj = JSValueToObject(c, ref, nil) else { return nil }
        if kind == kJSTypedArrayTypeArrayBuffer {
            guard let p = JSObjectGetArrayBufferBytesPtr(c, obj, nil) else { return Data() }
            return Data(bytes: p, count: JSObjectGetArrayBufferByteLength(c, obj, nil))
        }
        guard let p = JSObjectGetTypedArrayBytesPtr(c, obj, nil) else { return Data() }
        // The pointer is to the backing buffer, so the view's offset must be added.
        return Data(bytes: p + JSObjectGetTypedArrayByteOffset(c, obj, nil),
                    count: JSObjectGetTypedArrayByteLength(c, obj, nil))
    }
}
