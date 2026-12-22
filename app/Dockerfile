# Unprivileged nginx: runs as UID 101 and listens on 8080, so no root and no NET_BIND_SERVICE.
# 1.31 = mainline branch. Stable 1.30 has no image with the fixes for the CVEs that
# .trivyignore used to accept (latest published: 1.30.6), mainline 1.31.7 is published.
# The tag moves with patch releases; Trivy in CI decides whether it is clean.
FROM nginxinc/nginx-unprivileged:1.31-alpine

# Pick up Alpine security fixes released after the base image was built.
USER root
RUN apk upgrade --no-cache
USER 101

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY index.html /usr/share/nginx/html/index.html
EXPOSE 8080
