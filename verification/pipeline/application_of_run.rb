# frozen_string_literal: true

module Pipeline
  # Names the application that a conformance on the application boots
  # (a contract's `observed_by ..., on: :application`): the folder it runs
  # in, printed on one line, or a sentence on standard error and exit 1.
  #
  #   ruby application_of_run.rb <checked app> <shop fixture> [<SIGFACTORY_TARGET_GEMFILE>]
  #
  # Only SIGFACTORY_TARGET_GEMFILE names a copy of the target. The Gemfile
  # that SIGFACTORY_CONFORMANCE_GEMFILE names says which gems the shop loads,
  # and a run cannot tell whether it is a copy of the target or a shop with
  # other versions. Reading it as the target let such a conformance boot the
  # shop while the run checked another application, with no word about it.
  module ApplicationOfRun
    # The folder to boot, or the reason there is none.
    def self.decide(app, shop, target_gemfile) #: [String?, String?]
      checked_is_shop = same?(app, shop)
      if target_gemfile.nil? || target_gemfile.empty?
        return [shop, nil] if checked_is_shop

        return [nil, "a conformance on the application boots the application the run checks, " \
                     "and no copy of it is named: set SIGFACTORY_TARGET_GEMFILE to the Gemfile " \
                     "of a copy of #{app} whose bundle is installed"]
      end
      folder = File.dirname(File.expand_path(target_gemfile))
      return [shop, nil] if checked_is_shop && same?(folder, shop)
      if same?(folder, shop) && !checked_is_shop
        return [nil, "SIGFACTORY_TARGET_GEMFILE names the shop fixture's Gemfile, and the run " \
                     "checks #{app}: name a copy of #{app} whose bundle is installed"]
      end
      unless File.file?(File.join(folder, "config", "application.rb"))
        return [nil, "SIGFACTORY_TARGET_GEMFILE names #{target_gemfile}, whose folder holds no " \
                     "config/application.rb: name the Gemfile of a copy of #{app} whose bundle is installed"]
      end
      [folder, nil]
    end

    def self.same?(one, other) #: bool
      File.realpath(one) == File.realpath(other)
    rescue SystemCallError
      false
    end
  end
end

if $PROGRAM_NAME == __FILE__
  folder, reason = Pipeline::ApplicationOfRun.decide(ARGV.fetch(0), ARGV.fetch(1), ARGV[2])
  abort reason if reason
  puts folder
end
