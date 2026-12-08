# Sourced by .travis.yml: installs the pinned toolchains of docs/ci/pipeline.md and puts them on the PATH.

install_uv() {
  if [ "$TRAVIS_OS_NAME" = windows ]; then
    powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://astral.sh/uv/$UV_VERSION/install.ps1 | iex"
    # Into the cache folder of .travis.yml, not %LOCALAPPDATA%, so that Travis CI keeps it.
    export UV_CACHE_DIR=$(cygpath --windows "$HOME/.cache/uv")
  else
    curl --fail --silent --show-error --location "https://astral.sh/uv/$UV_VERSION/install.sh" | sh
  fi
  export PATH="$HOME/.local/bin:$PATH"
}

install_flutter() {
  # Into the cache folder of .travis.yml, not %LOCALAPPDATA%, so that Travis CI keeps it.
  [ "$TRAVIS_OS_NAME" != windows ] || export PUB_CACHE=$(cygpath --windows "$HOME/.pub-cache")
  git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$HOME/flutter"
  export PATH="$HOME/flutter/bin:$PATH"
  flutter --version
}

# Flutter needs Visual Studio 2019 or later; the Windows image has the 2017 build tools only. The
# installer prints nothing for minutes: travis_wait keeps the job from being stopped as idle.
install_vs_build_tools() {
  local status=0
  travis_wait 40 choco install --yes --no-progress visualstudio2022-workload-vctools \
    --package-parameters "--includeRecommended" || status=$?
  # 3010: installed, Windows asks for a restart that the build tools do not need. Bash only sees the
  # low 8 bits of an exit code, so 3010 arrives as 194.
  if [ "$status" != 0 ] && [ "$status" != $((3010 % 256)) ]; then
    echo "The Visual Studio build tools did not install (choco exit code $status)."
    return "$status"
  fi
  # Flutter links the plugins with symbolic links, which Windows allows in developer mode.
  MSYS_NO_PATHCONV=1 reg add 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' \
    /t REG_DWORD /f /v AllowDevelopmentWithoutDevLicense /d 1
}

# Java 17 and the command-line tools; Gradle downloads the platform, build tools and NDK the app
# asks for, once the licences are accepted.
install_android_sdk() {
  sudo apt-get install -y -qq openjdk-17-jdk-headless
  export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
  export ANDROID_HOME="$HOME/android-sdk"
  local zip=commandlinetools-linux-${ANDROID_CMDLINE_TOOLS}_latest.zip
  curl --fail --silent --show-error --location --retry 5 --output "/tmp/$zip" \
    "https://dl.google.com/android/repository/$zip"
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  unzip -q "/tmp/$zip" -d "$ANDROID_HOME/cmdline-tools"
  mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"
  yes | sdkmanager --licenses > /dev/null
  sdkmanager --install platform-tools > /dev/null
  flutter config --android-sdk "$ANDROID_HOME"
}

# Stops the job as passed when the pull request or the push does not change `part` (see
# .travis/changed.sh).
skip_unless_changed() {
  local status=0
  .travis/changed.sh "$1" || status=$?
  case $status in
    0) ;;
    1)
      echo "This change does not touch the $1: nothing to check."
      travis_terminate 0
      ;;
    *)
      echo "Cannot tell whether the $1 changed (status $status)."
      travis_terminate 1
      ;;
  esac
}
