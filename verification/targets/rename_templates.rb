# frozen_string_literal: true

# Give the checker the same Ruby that the gem reads for each template.
# Only the disposable clone gets these files. The original templates stay
# in the search so a text refusal is still a refusal.
require_relative "../../lib/sigfactory/facts"
require_relative "../../lib/sigfactory/templates"

module RenameTemplates
  def self.write(root, facts)
    raise "Template checking is off" unless facts.check_templates

    directory = File.realpath(root)
    Sigfactory::Templates.read(facts).map do |read|
      # A view path may leave the checkout. Never write through a link
      # into the application that supplied the facts.
      path = File.expand_path(read.checked, directory)
      unless path == File.join(directory, read.checked) && File.realpath(File.dirname(path)) == File.dirname(path)
        raise "Template outside the clone: #{read.path}"
      end
      File.open(path, "wx") { _1.write(read.text) }
      read.checked
    end
  end
end

if $PROGRAM_NAME == __FILE__
  app, run = ARGV
  facts = Sigfactory::Facts.load(File.join(app, ".sigfactory/facts.json"))
  paths = RenameTemplates.write(File.join(run, "checked"), facts)
  File.write(File.join(run, "templates.json"), JSON.generate(paths))
end
