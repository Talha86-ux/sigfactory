# frozen_string_literal: true

require "digest"
require "fileutils"
require "tmpdir"
require "rubygems/installer"

# Gives a conformance a folder where some gem archives are installed, for a child
# Ruby to run on (GEM_PATH). Installing the archives of a lock takes seconds
# (13.5 s for the Active Support closure of the assertion conformance), so a
# folder can be kept for the next run: SIGFACTORY_INSTALL_CACHE names the
# root where kept folders live. With no root, the folder is temporary and
# goes when the block ends, as before.
#
# A kept folder is named after the SHA-256 of each archive, in order, and
# of RUBY_DESCRIPTION: other bytes or another Ruby give another folder, and
# a gem with a native extension is built for the Ruby that uses it. The
# install runs in a temporary sibling that is renamed into place only when
# every archive is installed, so a run that was killed, or two runs at the
# same time, never leave a half folder that a later run would trust.
#
# The caller must not write into the folder: another run can share it.
module InstalledArchives
  ROOT = "SIGFACTORY_INSTALL_CACHE"

  def self.key(archives)
    Digest::SHA256.hexdigest([*archives.map { Digest::SHA256.file(_1).hexdigest }, RUBY_DESCRIPTION].join("\n"))
  end

  def self.within(archives, root = ENV[ROOT].to_s)
    if root.empty?
      Dir.mktmpdir("sigfactory-archives-") do |folder|
        install(archives, folder)
        return yield folder
      end
    end
    yield kept(archives, File.expand_path(root))
  end

  # The kept folder for the archives under root, installed if it is not
  # there yet.
  def self.kept(archives, root)
    folder = File.join(root, key(archives))
    return folder if Dir.exist?(folder)

    FileUtils.mkdir_p(root)
    staging = Dir.mktmpdir(".installing-", root)
    begin
      install(archives, staging)
      File.rename(staging, folder)
    rescue Errno::EEXIST, Errno::ENOTEMPTY
      # Another run put the same folder in place first, from the same bytes.
      FileUtils.rm_rf(staging)
    rescue Exception
      FileUtils.rm_rf(staging)
      raise
    end
    folder
  end

  def self.install(archives, folder)
    # The conformances print their result as JSON on standard output, so the
    # installer's progress lines go to standard error.
    Gem::DefaultUserInteraction.use_ui(Gem::StreamUI.new($stdin, $stderr, $stderr, false)) do
      archives.each do |file|
        Gem::Installer.at(file, install_dir: folder, ignore_dependencies: true, document: [], wrappers: false).install
      end
    end
  end
end
