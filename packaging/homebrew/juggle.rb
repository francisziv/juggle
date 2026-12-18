# The Homebrew cask for Juggle. It lives in the juggle-team/homebrew-tap repository as Casks/juggle.rb;
# this copy is its template: scripts/release.sh fills in the version and the disk image's checksum and writes
# dist/juggle.rb, which is what gets published (docs/RELEASING.md).
cask "juggle" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/juggle-team/juggle/releases/download/v#{version}/Juggle-#{version}.dmg"
  name "Juggle"
  desc "Keeps every Claude and Codex session in sight and tells you which one needs you"
  homepage "https://github.com/juggle-team/juggle"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Sparkle keeps it up to date once installed.
  auto_updates true
  depends_on macos: ">= :ventura"

  app "Juggle.app"

  uninstall quit: "io.github.francisziv.juggle"

  zap trash: [
    "~/Library/Application Support/Juggle",
    "~/Library/Caches/io.github.francisziv.juggle",
    "~/Library/HTTPStorages/io.github.francisziv.juggle",
    "~/Library/Preferences/io.github.francisziv.juggle.plist",
  ]

  caveats <<~EOS
    Juggle's hook stays in each Claude Code config folder's settings.json and in
    ~/.claude/hooks/sessions-hook.sh after the app is removed. To take it out, run
    uninstall.sh from https://github.com/juggle-team/juggle, or delete the entries
    that run sessions-hook.sh.
  EOS
end
