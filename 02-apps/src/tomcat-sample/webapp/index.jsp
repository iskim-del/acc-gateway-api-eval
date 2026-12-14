<%@ page contentType="text/plain; charset=UTF-8" import="java.util.*,java.net.InetAddress" %><%
    // tomcat-sample: 세션 ID, Pod hostname, 요청 헤더 출력 (TC07 sticky session 확인용)
    session.setAttribute("hits", (session.getAttribute("hits") == null ? 0 : (Integer) session.getAttribute("hits")) + 1);
    out.println("pod: " + InetAddress.getLocalHost().getHostName());
    out.println("sessionId: " + session.getId());
    out.println("sessionNew: " + session.isNew());
    out.println("sessionHits: " + session.getAttribute("hits"));
    out.println("method: " + request.getMethod());
    out.println("uri: " + request.getRequestURI() + (request.getQueryString() != null ? "?" + request.getQueryString() : ""));
    out.println("remoteAddr: " + request.getRemoteAddr());
    out.println("--- headers ---");
    for (Enumeration<String> names = request.getHeaderNames(); names.hasMoreElements();) {
        String n = names.nextElement();
        for (Enumeration<String> vs = request.getHeaders(n); vs.hasMoreElements();) {
            out.println(n + ": " + vs.nextElement());
        }
    }
%>
