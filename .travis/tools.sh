# Sourced by .travis.yml: installs the pinned toolchains of docs/ci/pipeline.md and puts them on the PATH.

install_uv() {
  curl --fail --silent --show-error --location "https://astral.sh/uv/$UV_VERSION/install.sh" | sh
  export PATH="$HOME/.local/bin:$PATH"
}

install_flutter() {
  git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$HOME/flutter"
  export PATH="$HOME/flutter/bin:$PATH"
  flutter --version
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

# Stops the job as passed when the pull request does not change `part` (see .travis/changed.sh).
skip_unless_changed() {
  local status=0
  .travis/changed.sh "$1" || status=$?
  case $status in
    0) ;;
    1)
      echo "This pull request does not change the $1: nothing to check."
      travis_terminate 0
      ;;
    *)
      echo "Cannot tell whether the $1 changed (status $status)."
      travis_terminate 1
      ;;
  esac
}
