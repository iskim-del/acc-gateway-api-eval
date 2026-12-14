<%@ page contentType="text/plain; charset=UTF-8" import="java.io.InputStream,java.net.InetAddress" %><%
    // /upload : 요청 본문을 저장하지 않고 읽어서 바이트 수만 응답 (TC08 대용량 업로드 확인용)
    if (!"POST".equals(request.getMethod()) && !"PUT".equals(request.getMethod())) {
        response.setStatus(405);
        out.println("use POST or PUT");
        return;
    }
    long total = 0;
    long start = System.currentTimeMillis();
    byte[] buf = new byte[64 * 1024];
    try (InputStream in = request.getInputStream()) {
        for (int n; (n = in.read(buf)) != -1;) total += n;
    }
    out.println("pod: " + InetAddress.getLocalHost().getHostName());
    out.println("contentLength: " + request.getContentLengthLong());
    out.println("receivedBytes: " + total);
    out.println("elapsedMs: " + (System.currentTimeMillis() - start));
%>
