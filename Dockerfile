FROM fedora:44
LABEL maintainer="nuno.fonseca at gmail.com"
LABEL version="0.4.0"

## wrapper to msi
RUN printf '#!/usr/bin/env bash\nsource /opt/msi_install/msi_env.sh\nexec /opt/msi_install/bin/msi "$@"\n' > /usr/bin/msi \
    && chmod a+x /usr/bin/msi

COPY scripts ./scripts/
COPY template ./template/
COPY LICENSE README.md ./
RUN chmod a+x scripts/msi_install.sh

RUN dnf update -y && dnf install -y \
    bash bzip2 bzip2-devel cmake EMBOSS gcc gcc-c++ git grep \
    java-latest-openjdk-headless libcurl-devel make ncurses-devel \
    openssl-devel pandoc perl python3 python3-devel python3-pip \
    python-unversioned-command R tar time unzip wget which xz-devel zlib-devel \
    && dnf clean all

RUN ./scripts/msi_install.sh -i /opt/msi_install
WORKDIR /opt/msi
