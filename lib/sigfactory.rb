# frozen_string_literal: true
# rbs_inline: enabled

# sigfactory reads a booted Rails app's models, writes RBS that names every
# column and association, and reports Steep's diagnostics in the model's
# words. Requiring it loads Steep but never Rails: only the child process
# that `sigfactory facts` starts boots the app.
require_relative "sigfactory/version"
require_relative "sigfactory/cli"
