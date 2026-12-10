# Harrbor builder: everything needed to build Harrbor for Android and Windows on this server.
# Built once by lib/harrbor.py (docker build), kept between builds; Gradle's downloads live in a volume.
FROM eclipse-temurin:21-jdk-noble
ARG GRADLE_VERSION=9.9.3
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      nsis p7zip-full unzip zip curl ca-certificates librsvg2-bin icoutils python3 \
    && rm -rf /var/lib/apt/lists/*
ENV ANDROID_HOME=/opt/android-sdk ANDROID_SDK_ROOT=/opt/android-sdk
RUN set -e; mkdir -p $ANDROID_HOME/cmdline-tools; \
    f=$(curl -fsSL https://dl.google.com/android/repository/repository2-3.xml | grep -o 'commandlinetools-linux-[0-9]*_latest.zip' | sort -V | tail -1); \
    curl -fsSL -o /tmp/ct.zip "https://dl.google.com/android/repository/$f"; \
    unzip -q /tmp/ct.zip -d $ANDROID_HOME/cmdline-tools; mv $ANDROID_HOME/cmdline-tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest; rm /tmp/ct.zip
# the Android CLI (sdkmanager's replacement) installs the platform and build tools and records the licence
ARG ANDROID_PLATFORM=android-37.2
ARG BUILD_TOOLS=36.0.0
RUN $ANDROID_HOME/cmdline-tools/latest/bin/android --no-metrics --sdk=$ANDROID_HOME sdk install "platforms;${ANDROID_PLATFORM}" "build-tools;${BUILD_TOOLS}" "platform-tools" \
    && test -s $ANDROID_HOME/licenses/android-sdk-license
RUN set -e; curl -fsSL -o /tmp/g.zip "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip"; \
    unzip -q /tmp/g.zip -d /opt; mv /opt/gradle-${GRADLE_VERSION} /opt/gradle; rm /tmp/g.zip
ENV PATH=/opt/gradle/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH
