<%@ page contentType="text/plain; charset=UTF-8" import="java.net.InetAddress" %><%
    // /sleep?s=N : N초 후 응답 (TC09 timeout 확인용, 최대 600초)
    int s = 0;
    try { s = Integer.parseInt(request.getParameter("s")); } catch (Exception e) { s = 0; }
    s = Math.max(0, Math.min(s, 600));
    long start = System.currentTimeMillis();
    Thread.sleep(s * 1000L);
    out.println("pod: " + InetAddress.getLocalHost().getHostName());
    out.println("slept: " + s + "s (actual " + (System.currentTimeMillis() - start) + "ms)");
%>
