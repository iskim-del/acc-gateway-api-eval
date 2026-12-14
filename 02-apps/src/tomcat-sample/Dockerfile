FROM tomcat:9.0-jdk17-temurin
# 기본 webapps(관리 콘솔 등)는 넣지 않고 샘플 앱만 ROOT로 배포한다.
RUN rm -rf /usr/local/tomcat/webapps/*
COPY webapp/ /usr/local/tomcat/webapps/ROOT/
EXPOSE 8080
CMD ["catalina.sh", "run"]
