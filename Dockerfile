# 注意：基础镜像需先从 docker/ciewer-base 构建（见该目录 README），默认标签为 keking/ciewer-base:5.0.0。
# 如果直接使用 Docker Hub 上 keking 组织已发布的旧基础镜像，可把 FROM 改回 keking/kkfileview-base:5.0.0。
FROM keking/ciewer-base:5.0.0
# 镜像只需要应用 jar 与配置：JRE、LibreOffice、中文字体都在基础镜像里。
# （旧写法 ADD server/target/Ciewer-*.tar.gz 依赖 maven-assembly 产物，该产物已移除。）
COPY server/target/Ciewer-*.jar /opt/Ciewer/bin/
COPY server/src/main/config/application.properties /opt/Ciewer/config/
ENV CIEWER_BIN_FOLDER=/opt/Ciewer/bin
ENTRYPOINT ["java","-Dfile.encoding=UTF-8","-Dspring.config.location=/opt/Ciewer/config/application.properties","-jar","/opt/Ciewer/bin/Ciewer-5.1.0.jar"]