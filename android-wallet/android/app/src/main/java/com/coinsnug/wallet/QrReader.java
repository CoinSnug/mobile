package com.coinsnug.wallet;
import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.multi.qrcode.QRCodeMultiReader;
import java.util.Collections;

final class QrReader {
    // The first five bytes are width, height and display rotation. Only luma follows.
    static String decode(byte[] frame) {
        if (frame.length < 5) throw new IllegalArgumentException();
        int w=(frame[0]&255)*256+(frame[1]&255);
        int h=(frame[2]&255)*256+(frame[3]&255);
        if(w<32 || h<32 || w>1280 || h>1280 || w*h>921600 || frame.length!=5+w*h)
            throw new IllegalArgumentException();
        byte[] pixels=java.util.Arrays.copyOfRange(frame,5,frame.length);
        try {
            LuminanceSource source=new PlanarYUVLuminanceSource(pixels,w,h,0,0,w,h,false);
            BinaryBitmap image=new BinaryBitmap(new HybridBinarizer(source));
            Result[] results=new QRCodeMultiReader().decodeMultiple(image,
                Collections.singletonMap(DecodeHintType.TRY_HARDER, Boolean.TRUE));
            if(results.length==0)return null;
            if(results.length!=1)return "";
            String text=results[0].getText();
            return text!=null && text.length()<=136 ? text : "";
        } catch (NotFoundException none) {
            return null;
        } finally { java.util.Arrays.fill(pixels,(byte)0); }
    }
}
