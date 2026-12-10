# 注意：基础镜像需先从 docker/ciewer-base 构建（见该目录 README），默认标签为 keking/ciewer-base:5.0.0。
# 如果直接使用 Docker Hub 上 keking 组织已发布的旧基础镜像，可把 FROM 改回 keking/kkfileview-base:5.0.0。
FROM keking/ciewer-base:5.0.0
ADD server/target/Ciewer-*.tar.gz /opt/
ENV CIEWER_BIN_FOLDER=/opt/Ciewer-5.1.0/bin
ENTRYPOINT ["java","-Dfile.encoding=UTF-8","-Dspring.config.location=/opt/Ciewer-5.1.0/config/application.properties","-jar","/opt/Ciewer-5.1.0/bin/Ciewer-5.1.0.jar"]