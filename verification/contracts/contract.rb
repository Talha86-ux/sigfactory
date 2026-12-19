# frozen_string_literal: true

# The one way to write a contract. A contract is a class that inherits
# from `Contracts::Contract`. Its head says what it is and what it stands
# on, in the words below, and three methods say the rest:
#
#   class StampReader < Contract
#     about "What `ParcelPost::Stamp#code` gives."
#     after "numeric_parsers"
#     stands_on "parcel_post", "lib/parcel_post/stamp.rb" => ["ParcelPost::Stamp#code: @code"]
#     at_run_time "ParcelPost.codes", guarded: "the contract stops when ..."
#     derives "the kinds of a stamp, read from the locked ParcelPost::Stamp"
#     observed_by "stamp_reader_conformance"
#     asks("config/parcels.rb") { |text| text.scan(/stamp :(\w+)/).flatten }
#     assumes "no application file opens ParcelPost::Stamp again"
#
#     def self.write(page) ... end              # what it adds to the signatures
#     def self.examples(probe, report) ... end  # uses the checker must accept or refuse
#     def self.certify(lean, report, signatures) ... end  # what Lean decides for one run
#   end
#
# Boundary: this file knows the words, the three helpers that the methods
# get (a page, a probe, a Lean file), and what the pipeline asks of a
# contract. It knows no gem, no Lean model, and nothing of what one
# contract writes.

require "json"
require "rbs"
# A contract loads a reader of readers/ as `require "readers/<name>"`, one
# short line that holds wherever its folder sits, in place of a relative
# path that counts the folders up to verification/.
verification = File.expand_path("..", __dir__)
$LOAD_PATH.unshift(verification) unless $LOAD_PATH.include?(verification)
require_relative "../dependencies/locked_files"
# The read of the class bodies of the application, which most contracts
# use on `page.files`.
require "readers/schema"
require "readers/declared_superclasses"

module Contracts
  class Contract
    HOLDS = %i[guarded assumed free].freeze
    # An instance method as `Owner#name`, the owner named in full.
    INSTANCE_METHOD = /\A[A-Z]\w*(?:::[A-Z]\w*)*#[^\s#.]+\z/
    # The same for a method a library makes on a class of the app, whose
    # owner is the value the app fills in, as `%{model}#%{singular}?`.
    MADE_METHOD = /\A(?:[A-Z]\w*(?:::[A-Z]\w*)*|%\{\w+\})#[^\s#.]+\z/
    # A method a type is given for: an instance method, or a method of the
    # module or class object itself as `Owner::<<self#name`, which is an
    # instance method of its singleton class, as the reviewed list keys a
    # method of `class << self`.
    GIVEN_METHOD = /\A[A-Z]\w*(?:::[A-Z]\w*)*(?:::<<self)?#[^\s#.]+\z/
    # A method a type stands on, as the reviewed list keys it: an instance
    # method, a method of `class << self` as `Owner::<<self#name`, or a
    # method that `def self.name` defines as `Owner.name`.
    PREMISE_METHOD = /\A[A-Z]\w*(?:::[A-Z]\w*)*(?:(?:::<<self)?#|\.)[^\s#.]+\z/
    # A method of a class the library makes for each value the app holds,
    # as `%{model}::ActiveRecord_Relation#find_each`, or of the value's own
    # object, as `%{model}::<<self#find_each`.
    ANSWERED_METHOD = /\A%\{\w+\}(?:::[A-Z]\w*)*(?:::<<self)?#[^\s#.%]+\z/

    class << self
      def inherited(contract)
        super
        contract.instance_variable_set(:@premises, {})
        contract.instance_variable_set(:@parts, {})
        contract.instance_variable_set(:@evidence, {})
        contract.instance_variable_set(:@partial, [])
        contract.instance_variable_set(:@unloaded, [])
        contract.instance_variable_set(:@where_loaded, [])
        contract.instance_variable_set(:@run_time_values, {})
        contract.instance_variable_set(:@observers, [])
        contract.instance_variable_set(:@conformance_gems, nil)
        contract.instance_variable_set(:@derived, [])
        contract.instance_variable_set(:@assumptions, [])
        contract.instance_variable_set(:@questions, {})
        contract.instance_variable_set(:@certified_with, [])
        contract.instance_variable_set(:@gives, [])
        contract.instance_variable_set(:@guards, [])
        contract.instance_variable_set(:@forwards, [])
        contract.instance_variable_set(:@spec_groups, [])
        contract.instance_variable_set(:@renders, [])
        contract.instance_variable_set(:@writes, [])
        contract.instance_variable_set(:@helper_tests, [])
        contract.instance_variable_set(:@routed_tests, [])
        contract.instance_variable_set(:@answers, [])
      end

      # The same type must select the same module for an explicit type
      # and for a missing type supplied from a path.
      def spec_groups(groups = nil, shared: [], folders: nil, by: nil)
        return @spec_groups unless groups

        raise ArgumentError, "a folder needs a group type" unless (folders.values - groups.keys).empty?
        raise ArgumentError, "a group needs reviewed methods" if by.nil? || by.empty?

        @spec_groups << { groups:, shared:, folders:, by: }
      end

      # Ship the key rule only where the app holds every reviewed step
      # from lookup to serialization.
      def accepts_string_ids = @string_ids = true
      def string_ids? = @string_ids == true

      attr_reader :premises, :parts, :partial, :unloaded, :where_loaded, :run_time_values, :observers, :assumptions, :derived, :questions, :certified_with

      # Whose gems the contract's own conformance runs on: nil for the gems
      # the pipeline's conformances share, :target for the target's own,
      # :archives for the locked archives installed for a child Ruby.
      attr_reader :conformance_gems

      # One sentence on what the contract types.
      def about(sentence = nil) = sentence ? @about = sentence : @about

      # The stage of the pipeline, or the contract, whose signatures this one reads.
      def after(place = nil) = place ? @after = place : (@after || PLACES.last)

      # The lines of a gem's files that the contract reads, each named by
      # its method. The block gives more evidence of one file, or nil when
      # the file does not say what the contract needs.
      #
      # `part:` names lines that only a part of the contract stands on,
      # such as what it adds for a system test. The contract writes
      # without them: it asks `page.part?(:name)` and leaves that part out
      # where the lock does not hold the lines.
      #
      # `partial: true` says that each text is a part of its line: the
      # line also holds what the contract does not read, such as the
      # arguments of a call that go on to the next line.
      #
      # `loaded: false` says that the contract's conformance does not load
      # these files: it does what the lines do by itself, such as
      # registering the type that a gem's engine registers at boot. The
      # lines are then held by the locked archive alone, and the
      # conformance runs in a bundle that does not hold the gem.
      #
      # `where_loaded: true` says that each of these files is one of
      # several, as the schema statements of each database adapter, of
      # which an app runs the one it loads. The gem holds a type that
      # stands on them where the app cannot load a method's owner, and
      # holds the app to the body of each one it loads.
      def stands_on(gem, files = {}, part: nil, partial: false, loaded: true, where_loaded: false, **more, &evidence)
        # The files may come with no braces around them, which Ruby hands
        # over beside `part:`.
        files = files.merge(more)
        @partial.concat(files.keys) if partial
        @unloaded.concat(files.keys) unless loaded
        @where_loaded.concat(files.keys) if where_loaded
        held = part ? (@parts[part] ||= {}) : @premises
        (held[gem] ||= {}).merge!(files)
        files.each_key { @evidence[_1] = evidence } if evidence
      end

      # What the contract reads from the locked code itself on each run,
      # in place of a marker line: one sentence a premise. The block of
      # `stands_on` does the reading.
      def derives(*sentences) = @derived.concat(sentences)

      # A type the gem ships for one instance method of a library, as
      # `Owner#name`, where the owner is the module or class that Ruby
      # names as the method's owner, or for a method of the object of a
      # module or class, as `Owner::<<self#name`. The type is an RBS method type that
      # names every class and module from the root; `write` reads the same
      # constant, so the type the pipeline writes and probes is the type
      # the gem ships. `by:` names the methods of the library whose bodies
      # the type stands on, each as `Owner#name`. It is narrower than the
      # markers on purpose: a change of another method the contract reads
      # must not take this type away. shipped.rb builds the gem's file.
      # For a method that a call in a class body defines, as `delegate`
      # does, `defined_by:` is the text of that statement in a file the
      # contract stands on, and `shape:` the parameters as the untyped
      # skeleton writes them, since no def gives them. With no arguments it
      # gives the list. For Ruby's own reader of an instance variable, as
      # `attr_internal` makes one, `reads:` names the variable, and `by:`
      # holds every def of the contract's gems that writes it: the type of
      # the reader is the type of what they write. `writers:` names, by
      # name, each of those defs that is public, and the writer an accessor
      # makes beside the reader: a call of one in the app
      # can write any value there, so the gem withholds the type where the
      # app's code calls one. `through:` names such a reader that the
      # method reads through, as a `delegate` to it does: the method then
      # stands on the reader's writers too, and the builder copies them
      # from the reader's row. `keeps:` names the instance variable that a
      # def keeps its value in, as `@errors ||= Errors.new(self)` does, with
      # every def of the contract's gems that writes it in `by:`: a write of
      # the app's on such an object takes the type away. With keeps:,
      # writers: names the writer an accessor of the variable makes, as
      # `attr_writer :application` does: it has no body to review, and a
      # call of it in the app takes the type away. writers: only ever takes
      # a type away, so a writer it names never makes a type wrong.
      # A type that names a class the booted app decides, as the class of
      # Rails.application, holds it as `%{application}`, with `expands:`
      # naming where the app reads it, and no generator: the method is a
      # plain def, and only its type is filled. With no `%{...}` anywhere,
      # `expands:` is a gate: the member stands where the booted app holds
      # one value of the expansion, and is left untyped where it holds
      # none, as for a value the reviewed bodies read at run time that
      # only the booted app can settle.
      # For the methods that one def of the library makes for each value
      # the app holds, as Devise's `define_helpers` makes `current_user`
      # for each mapping, `generator:` names that def, which is in `by:`,
      # `expands:` names where the booted app reads the values, and the
      # method's name, its type, and `keeps:` hold them as `%{scope}`.
      # `defined_by:` is then the text of the def line inside the
      # generator's body, and `shape:` its parameters.
      # For a method of a class the library makes for each value, as
      # Active Record makes `Model::ActiveRecord_Relation` for each model,
      # which answers it with the def of a module it has, the owner holds
      # the value, as `%{model}::ActiveRecord_Relation#find_each`,
      # `answered_by:` names that module, as `ActiveRecord::Batches`, and
      # `expands:` where the booted app reads the values. The def is the
      # module's: by its name, or by `defined_by:` for a statement. Where
      # the gem builds the arguments of such a method from each model, as
      # the writers update takes, `registry:` names the gem's registry
      # entry that builds them, and the type is the result the bodies give.
      # `partial: true` says that the type answers only the calls that
      # name the value it is filled with, as `create(:user)` names one
      # factory: the gem joins the overloads of every value, and any other
      # call keeps the untyped overload of the method's shape.
      # `assumes:` names what this type alone takes for granted of the
      # app, beside what the whole contract assumes (`assumes`): a type
      # derived on a condition is kept apart from the contract's checked
      # types, and an app that says the sentence does not hold
      # (`Sigfactory.does_not_hold`) takes back only this type.
      # `calls:` names each method of by: that a body the type stands on
      # calls on self by its name, as redirect_to calls the private
      # _extract_redirect_to_status: a class or module of the app that
      # answers the name ahead of that method's owner changes what the
      # body gives, and the signatures, which declare the method on the
      # owner, do not show it, so the gem withholds the type there.
      def gives(method = nil, type = nil, by: nil, defined_by: nil, shape: nil, reads: nil, writers: [], through: nil, keeps: nil, generator: nil, expands: nil, answered_by: nil,
                registry: nil, partial: false, assumes: [], calls: [])
        return @gives if method.nil? && type.nil? && by.nil?

        form = if answered_by then ANSWERED_METHOD
               elsif generator then MADE_METHOD
               else GIVEN_METHOD
               end
        raise ArgumentError, "gives #{method.inspect}: name an instance method as Owner#name, or a method of the object as Owner::<<self#name" unless method.is_a?(String) && method.match?(form)
        if answered_by
          raise ArgumentError, "gives #{method}: answered_by: names the module or class whose def answers, as ActiveRecord::Batches" unless answered_by.is_a?(String) && answered_by.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)
          raise ArgumentError, "gives #{method}: a class made for each value answers with a def of its own module, so answered_by: goes with expands: and without generator:, reads:, and keeps:" if expands.nil? || generator || reads || keeps
        end
        raise ArgumentError, "gives #{method}: the type is a String of RBS" unless type.is_a?(String)
        raise ArgumentError, "gives #{method}: registry: names the registry entry that builds the arguments for a class made for each model, so it goes with answered_by:" unless registry.nil? || (registry.is_a?(String) && answered_by)
        by = Array(by)
        raise ArgumentError, "gives #{method}: by: names the methods the type stands on, and is not empty" if by.empty?
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "gives #{method}: by: names each method as Owner#name, Owner::<<self#name for a method of class << self, or Owner.name for one of def self.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?
        raise ArgumentError, "gives #{method}: defined_by: and shape: go together" unless defined_by.nil? == shape.nil?
        raise ArgumentError, "gives #{method}: defined_by: is the text of one statement" unless defined_by.nil? || (defined_by.is_a?(String) && !defined_by.strip.empty?)

        raise ArgumentError, "gives #{method}: reads: names an instance variable, as \"@_request\"" unless reads.nil? || (reads.is_a?(String) && reads.match?(/\A@[a-z_]\w*\z/))
        raise ArgumentError, "gives #{method}: a reader has no statement of its own to name, so reads: goes without defined_by: and shape:" if reads && defined_by
        writers = Array(writers)
        raise ArgumentError, "gives #{method}: writers: names the public methods in by: that write the variable, so it goes with reads: or keeps:" if writers.any? && reads.nil? && keeps.nil?
        accessor = keeps && !keeps.include?("%{") ? "#{keeps.delete_prefix('@')}=" : nil
        stray = writers.reject { |name| name.is_a?(String) && (by.any? { _1.end_with?("##{name}") } || name == "#{method.split("#", 2).last}=" || name == accessor) }
        raise ArgumentError, "gives #{method}: writers: names methods of by:, or the accessor's own writer, by their names, not #{stray.map(&:inspect).join(', ')}" unless stray.empty?

        raise ArgumentError, "gives #{method}: through: names the reader the method reads through, as Owner#name" unless through.nil? || (through.is_a?(String) && through.match?(INSTANCE_METHOD))
        raise ArgumentError, "gives #{method}: a reader reads its variable itself, so through: goes without reads:" if through && reads
        raise ArgumentError, "gives #{method}: keeps: names an instance variable, as \"@errors\"" unless keeps.nil? || (keeps.is_a?(String) && keeps.match?(generator ? /\A@[a-z_%][\w%{}]*\z/ : /\A@[a-z_]\w*\z/))
        raise ArgumentError, "gives #{method}: keeps: names the variable of a def, so it goes without reads:, through:, and defined_by: (but for a method that generator: makes)" if keeps && (reads || through || (defined_by && generator.nil?))

        raise ArgumentError, "gives #{method}: a generator makes the method for each value of an expansion, so generator: goes with expands:" if generator && expands.nil?
        raise ArgumentError, "gives #{method}: generator: names a method of by:" unless generator.nil? || by.include?(generator)
        raise ArgumentError, "gives #{method}: a made method names the def line that makes it with defined_by: and shape:" if generator && defined_by.nil?
        named = [answered_by ? method.split("#", 2).last : method, keeps].compact.any? { _1.include?("%{") }
        raise ArgumentError, "gives #{method}: the name and keeps: hold %{...} exactly when generator: names the def that makes the method" unless named == !generator.nil?
        raise ArgumentError, "gives #{method}: the type holds %{...} only with expands:, which names where the app reads the values" if (named || !answered_by.nil? || type.include?("%{")) && expands.nil?

        raise ArgumentError, "gives #{method}: a partial type is made by a generator for each value, so partial: goes with generator: and expands:" if partial && (generator.nil? || expands.nil?)
        assumes = Array(assumes)
        raise ArgumentError, "gives #{method}: assumes: is a list of sentences" unless assumes.all? { _1.is_a?(String) && !_1.strip.empty? }
        calls = Array(calls)
        raise ArgumentError, "gives #{method}: calls: names methods of by: that its bodies call on self, as Owner#name" unless calls.all? { by.include?(_1) && _1.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*#[^\s#.]+\z/) }

        @gives << { method:, type:, by:, defined_by:, shape:, reads:, writers:, through:, keeps:, generator:, expands:, answered_by:, registry:, partial:, assumes:, calls: }

      end

      # A name that a library's method_missing answers on the instances of
      # a class, given as `Owner#name`, where the app's code runs the
      # statement `enabled_by` in the class's body, as `fixtures :all`
      # makes Active Record's TestFixtures answer each fixture set. No def
      # holds it, so the gem declares it in the skeleton of the owner.
      # `answered_by:` names the method_missing, which is in `by:`, the
      # methods the answer stands on. `required:` names what the file that
      # runs the statement requires, where the module that answers comes
      # from. A name made for each value of the app holds it as
      # `%{accessor}`, with `expands:`. `untyped:` declares the name with
      # no type, and says why. `overridden_by:` names the methods whose
      # call anywhere in the app's code can change what the library
      # answers, which leaves the name untyped. Without `enabled_by:`, every
      # instance of the library's own class answers, as FactoryBot's
      # definition proxy answers any name it does not define, so the gem
      # declares the name wherever the facts describe the class.
      def answers(method = nil, type = nil, by: nil, answered_by: nil, reads: nil, forwards_to: nil, on_include: nil, enabled_by: nil, required: nil, expands: nil, untyped: nil, overridden_by: [])
        return @answers if method.nil?

        raise ArgumentError, "answers #{method.inspect}: name an instance method as Owner#name" unless method.is_a?(String) && method.match?(MADE_METHOD)
        raise ArgumentError, "answers #{method}: the type is a String of RBS" unless type.is_a?(String)
        by = Array(by)
        raise ArgumentError, "answers #{method}: by: names the methods the answer stands on, answered_by: among them" unless answered_by.is_a?(String) && by.include?(answered_by)
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "answers #{method}: by: names each method as Owner#name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?
        raise ArgumentError, "answers #{method}: enabled_by: is the statement the class body runs, as \"fixtures :all\", or is left out" unless enabled_by.nil? || (enabled_by.is_a?(String) && !enabled_by.strip.empty?)
        if on_include
          unless on_include.is_a?(String) && on_include.match?(PREMISE_METHOD) && on_include.split("#").last == method.split("#").last &&
                 !reads && !forwards_to && !enabled_by && !required && !expands && type.end_with?(" -> untyped") && untyped
            raise ArgumentError, "answers #{method}: name the public method delegated on inclusion"
          end
        end
        if forwards_to
          unless forwards_to.is_a?(String) && forwards_to.match?(PREMISE_METHOD) && forwards_to.split("#").last == method.split("#").last &&
                 !reads && !enabled_by && !required && !expands && type.end_with?(" -> untyped") && untyped
            raise ArgumentError, "answers #{method}: forward the same public name with an untyped result"
          end
        end
        if reads
          raise ArgumentError, "answers #{method}: reads: names the same reader on its receiver" unless reads.is_a?(String) && reads.match?(PREMISE_METHOD) && reads.split("#").last == method.split("#").last
          raise ArgumentError, "answers #{method}: a session reader needs no setup and gives no result type" if enabled_by || required || expands || type != "() -> untyped" || !untyped
        end
        raise ArgumentError, "answers #{method}: the name or type holds %{...} exactly when expands: names where the app reads the values" unless (method + type).include?("%{") == !expands.nil?

        @answers << { method:, type:, by:, answered_by:, reads:, forwards_to:, on_include:, enabled_by:, required:, expands:, untyped:, overridden_by: Array(overridden_by) }
      end

      # A before callback of a library that stops the request unless a
      # reader holds a value, as Devise's `authenticate_user!` does for
      # `current_user`, given as `Owner#callback`. In a def that every way in
      # reaches only after the callback, the gem reads the reader as `type`,
      # which has no nil. The callback, the reader, and the test are made by
      # `generator:` for each value of `expands:`, as a `gives` with a
      # generator is, and `defined_by:` holds the def line of each in the
      # generator's body (`callback:`, `reader:`, `test:`), and `shape:` the
      # callback's parameters. `keeps:` names the variable the reader keeps
      # its value in, `clears:` the methods whose call can change it, and
      # `calls:` the library's methods the callback's body calls on self.
      # `by:` names every method the claim stands on, and `values:` the
      # values that no def holds, by the name Definitions::VALUES reads them
      # with, as the terminator that stops a controller's callbacks once one
      # rendered, redirected, or raised.
      def guards(method = nil, reader: nil, test: nil, type: nil, shape: nil, keeps: nil, clears: [], calls: [], by: nil, values: [], generator: nil, expands: nil, defined_by: nil)
        return @guards if method.nil?

        raise ArgumentError, "guards #{method.inspect}: name the callback as Owner#name" unless method.is_a?(String) && method.match?(MADE_METHOD)
        [reader, test, type, shape].each { raise ArgumentError, "guards #{method}: reader:, test:, type:, and shape: are Strings" unless _1.is_a?(String) }
        by = Array(by)
        raise ArgumentError, "guards #{method}: by: names the methods the claim stands on, and is not empty" if by.empty?
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "guards #{method}: by: names each method as Owner#name or Owner.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?
        raise ArgumentError, "guards #{method}: a generator makes the three methods for each value of expands:" unless generator && expands && by.include?(generator)
        raise ArgumentError, "guards #{method}: defined_by: holds the def line of the callback:, the reader:, and the test:" unless defined_by.is_a?(Hash) && defined_by.keys.sort == %i[callback reader test]
        raise ArgumentError, "guards #{method}: keeps: names an instance variable" unless keeps.nil? || keeps.match?(/\A@[a-z_%][\w%{}]*\z/)
        raise ArgumentError, "guards #{method}: clears: and calls: name methods by their names" unless (clears + calls).all? { _1.is_a?(String) && _1.match?(/\A[a-z_]\w*[?!]?\z/) }

        @guards << { method:, reader:, test:, type:, shape:, keeps:, clears:, calls:, by:, values: Array(values), generator:, expands:, defined_by: }
      end

      # A method of a library that defines, for each name it is given, a
      # def that passes every argument and the block to the same name of
      # another object and returns what that returns, as Action Pack's
      # `helper_method` does. The gem then types such a def of the app by
      # the method it calls, where the app holds the reviewed bodies of
      # `by:`, which names the method and every method that writes the def.
      def forwards(method = nil, by: nil)
        return @forwards if method.nil?

        raise ArgumentError, "forwards #{method.inspect}: name the method as Owner#name, Owner::<<self#name, or Owner.name" unless method.is_a?(String) && method.match?(PREMISE_METHOD)
        by = Array(by)
        raise ArgumentError, "forwards #{method}: by: names the method and every method that writes the def, so it holds #{method}" unless by.include?(method)
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "forwards #{method}: by: names each method as Owner#name or Owner.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?

        @forwards << { method:, by: }
      end

      # A method of a library that a template calls to render a partial it
      # names with `partial:`, and renders it with the view that called
      # the method, as turbo-rails' `turbo_stream` does. The gem then reads
      # such a partial in the view of each template that calls the method,
      # where the app holds the reviewed bodies of `by:`, which names the
      # method and every method between it and the render.
      # A caller may gain a callee in one body only. Each alternative
      # names that body and all the methods its claim needs together.
      def renders(method = nil, by: nil, bodies: {})
        return @renders if method.nil?

        raise ArgumentError, "renders #{method.inspect}: name the method as Owner#name" unless method.is_a?(String) && method.match?(INSTANCE_METHOD)
        by = Array(by)
        raise ArgumentError, "renders #{method}: by: names the method and every method between it and the render, so it holds #{method}" unless by.include?(method)
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "renders #{method}: by: names each method as Owner#name or Owner.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?

        raise ArgumentError, "a render body must name a method in by:" unless (bodies.keys - by).empty?

        @renders << { method:, by:, bodies: }
      end

      # A method of a library that writes one attribute of a record and
      # nothing else a reader of the record returns, but a belongs_to whose
      # key is that attribute, as Active Record's column writers do. The
      # gem then takes a call of such a writer in the app's code as a
      # change of those readers alone, where the app holds the reviewed
      # bodies of `by:`, which names the method, the def that writes each
      # column writer, and every method a belongs_to reader reads its key
      # through.
      def writes(method = nil, by: nil)
        return @writes if method.nil?

        raise ArgumentError, "writes #{method.inspect}: name the method as Owner#name" unless method.is_a?(String) && method.match?(INSTANCE_METHOD)
        by = Array(by)
        raise ArgumentError, "writes #{method}: by: names the method and every method the writer and the readers run through, so it holds #{method}" unless by.include?(method)
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "writes #{method}: by: names each method as Owner#name or Owner.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?

        @writes << { method:, by: }
      end

      # A test class of a library whose direct subclasses include the helper
      # module they test when Ruby makes their first instance, picked by the
      # name `tests` gives or else by the test's own name, as Action View's
      # TestCase does. The gem then reads a test of such a subclass with the
      # helper's methods, where the app holds the reviewed bodies of `by:`,
      # which names every method that picks and includes the helper.
      def helper_tests(klass = nil, by: nil) = test_rule(:helper_tests, @helper_tests, klass, by)

      # A test class of a library whose instances answer the app's route
      # helpers through method_missing, which hands a name it does not
      # define to an object that includes them, as Action Dispatch's
      # integration and system tests do. The gem then gives the route
      # helpers to the tests of its subclasses, where the app holds the
      # reviewed bodies of `by:`, which names every method on the way.
      def routed_tests(klass = nil, by: nil) = test_rule(:routed_tests, @routed_tests, klass, by)

      def test_rule(word, rows, klass, by)
        return rows if klass.nil?

        raise ArgumentError, "#{word} #{klass.inspect}: name the class as Owner" unless klass.is_a?(String) && klass.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)
        by = Array(by)
        raise ArgumentError, "#{word} #{klass}: by: names the methods the rule stands on, and is not empty" if by.empty?
        wrong = by.reject { _1.is_a?(String) && _1.match?(PREMISE_METHOD) }
        raise ArgumentError, "#{word} #{klass}: by: names each method as Owner#name or Owner.name, not #{wrong.map(&:inspect).join(', ')}" unless wrong.empty?

        rows << { class: klass, by: }
      end
      private :test_rule

      # A value that the reviewed methods read while they run, and how the
      # contract holds it: `guarded:`, `assumed:`, or `free:` with the
      # reason, or `:argument` when the Lean model takes it.
      def at_run_time(value, how = nil, **held)
        raise ArgumentError, "#{value}: say :argument, or one of #{HOLDS.join(', ')} with a reason" unless
          (how == :argument && held.empty?) || (how.nil? && held.size == 1 && HOLDS.include?(held.keys.first))
        @run_time_values[value] = how ? "argument" : "#{held.keys.first}: #{held.values.first}"
      end

      # The conformances that run the methods the contract reads. The
      # contract's own conformance runs on the gems that the pipeline's
      # conformances share, where the shop boots. `on: :target` says it
      # needs the target's own bundle instead, for a gem the shop does not
      # hold or one that the shop cannot boot with; such a conformance
      # boots no application. `on: :archives` says it runs in a child Ruby
      # on gems that the form installs from the locked archives
      # (conformance.rb). `on: :application` says it needs the application
      # of the run itself, booted in its test environment, for what only
      # that application's own code can answer, such as the routes that
      # its draw block gives. Such a conformance reads and writes no
      # database, and it runs on every run: nothing keys its result.
      def observed_by(*names, on: nil)
        raise ArgumentError, "a conformance runs on: :target, on: :archives, on: :application, or on the shared gems with no `on`" unless [nil, :target, :archives, :application].include?(on)
        @conformance_gems = on if on
        @observers.concat(names)
      end

      # What the contract's conformance must answer about one application,
      # where the cases depend on it, such as the names its routes file
      # gives. The block reads the question from the text of one file of
      # the application, and gives plain values that JSON holds. A path
      # with a `*` is a pattern: the block gets the text of each file it
      # matches, by path. The conformance finds the answers as
      # `check.asked`, the contract as `page.asked`, and a conformance
      # that answered another question than this run's stops the run.
      def asks(path, &question) = @questions[path] = question

      # What each question of `asks` gives for the application under root,
      # by its path or pattern: nil for a file the application does not
      # have. A link that leads out of the application is not the
      # application's file: one path gives nil, and a pattern stops the
      # run, because its answer would leave a file out and not say so.
      def asked(root)
        raise "#{name} asks about the application and got no root of one" unless root
        base = File.realpath(root)
        inside = ->(file) { File.realpath(file).start_with?("#{base}/") }
        @questions.to_h do |path, question|
          if path.include?("*")
            texts = Dir.glob(path, base:).sort.to_h do |found|
              file = File.join(base, found)
              raise "#{name} asks about #{found}, which leads out of the application" unless inside.(file)
              [found, File.binread(file)]
            end
            next [path, question.call(texts)]
          end
          file = File.join(base, path)
          [path, File.file?(file) && inside.(file) ? question.call(File.binread(file)) : nil]
        end
      end

      # What the contract takes for true of an application without a check.
      def assumes(*sentences) = @assumptions.concat(sentences)

      # The contracts whose Lean models the certificate uses beside the
      # contract's own: a checker that another model proves, asked about
      # lines that this contract wrote. `certify` names such a checker
      # with `lean.of("contract", "checker")`.
      def certifies_with(*names) = @certified_with.concat(names)

      # The evidence of each file the contract stands on, or nil when one
      # does not stand on this lock. The files of a part that stands on
      # this lock are among them, so the conformance is held to those too.
      def sources(lock, cache, held = standing(lock, cache))
        found = held(premises, lock, cache) or return
        held.each_value { found.merge!(_1) }
        found
      end

      # The evidence of each part whose lines this lock holds, by the
      # part's name.
      def standing(lock, cache)
        parts.filter_map { |name, files| (found = held(files, lock, cache)) && [name, found] }.to_h
      end

      private def evidence(files, lock, cache)
        LockedFiles.evidence(lock, cache, files:, partial: @partial) { |path, source| @evidence[path] ? @evidence[path].call(source) : {} }
      end

      # The evidence with a mark on each file that the conformance does
      # not load, so the plan carries the head's word to the conformance.
      private def held(files, lock, cache)
        found = evidence(files, lock, cache) or return
        found.each { |path, row| row[:loaded] = false if @unloaded.include?(path) }
      end

      # What the contract's conformance must find loaded before it runs
      # anything: this lock, and each file the contract stands on. With
      # `asks`, also what it must answer about the application under root.
      def plan(lock, cache, root = nil)
        held = standing(lock, cache)
        found = sources(lock, cache, held)
        return { unresolved: "missing matching source of #{premises.keys.join(', ')}" } unless found
        plan = { lock: Digest::SHA256.hexdigest(lock), sources: found }
        plan[:parts] = held.keys unless parts.empty?
        plan[:asked] = asked(root) unless @questions.empty?
        plan
      end

      # What the pipeline asks at the contract's place: the signatures with
      # the contract's own added, and its report.
      def render(run)
        page = Page.new(self, run)
        catch(:stopped) { write(page) }
        page.result
      end

      # What the pipeline asks at its end: how many uses the checker
      # refused. It raises when the refusals are not the ones `examples`
      # names. A contract that wrote nothing in this run has no use to
      # show, so no contract asks that itself. The report is as
      # report.json holds it, with strings for keys, in `examples` and in
      # `certify` alike.
      def probe(signature, report)
        return 0 unless respond_to?(:examples) && report[:written]
        probe = Probe.new(name.split("::").last)
        examples(probe, JSON.parse(JSON.generate(report)))
        probe.run(signature)
      end

      # The Lean file that decides on one run of the contract, from the
      # contract's folder of that run, or nil when the contract has none
      # or wrote nothing in that run.
      def certificate(folder)
        report = JSON.parse(File.read(File.join(folder, "report.json")))
        return unless respond_to?(:certify) && report["written"]
        lean = Lean.new(name.split("::").last, certified_with)
        certify(lean, report, Written.new(File.read(File.join(folder, "signature.rbs"))))
        lean.text
      end
    end
  end

  # What a contract's `write` gets: the run, and the words to add
  # signatures, to note facts for the report, and to stop.
  class Page
    attr_reader :run

    def initialize(contract, run)
      @contract = contract
      @run = run
      @added = +""
      @notes = {}
      @annotations = []
      @saved = []
      @entries = entries
    end

    def files = run.files
    def report = run.report
    # The signatures of the stages before this contract.
    def text = @text || run.text
    def written = Written.new(text)

    # Changes the signatures of the stages before, such as a member for an
    # interface that one of them declared. The block gets those signatures
    # and gives them back changed. What `add` adds comes after them.
    def rewrite = @text = yield(text)

    # What the contract's conformance saw the application's gems do. The
    # run stops here when no conformance ran, when it found other files
    # loaded than the ones the contract stands on, or when it ran on
    # another lock or answered another question than this run's.
    #
    # Each keyword names a fact that the contract's signatures are written
    # for, with its value. Where the conformance saw another value the
    # signatures would say what the gems do not do, so that is an error
    # of the run and not a reason to write nothing.
    #
    # A contract that writes has what it read here in its report as
    # `observations`, for `certify`.
    def observed(**written_for)
      seen = conformance
      differing = written_for.reject { |fact, value| seen[fact.to_s] == JSON.parse(JSON.generate(value)) }.keys
      return seen if differing.empty?
      raise "#{@contract.name}: the conformance saw another value of #{differing.join(', ')} than the contract is written for"
    end

    # The values of one expansion the gem reads in the booted application
    # (Sigfactory::Reflect::EXPANSIONS), as pipeline/app_facts.rb read
    # them once for the run: the one place the pipeline learns what only
    # the application holds, such as the classes each delegated_type
    # lists. The run stops here when the application could not be read.
    def app_facts(expansion)
      path = run.output && File.join(run.output, "app_facts.json")
      stop("the application's facts were not read") unless path && File.file?(path)
      read = JSON.parse(File.read(path))
      stop(read.fetch("unresolved")) if read["unresolved"]
      read.fetch("expansions").fetch(expansion)
    end

    # The report of a contract before this one, when it wrote in this
    # run, and nil when it did not: what a contract asks before it adds
    # to what the other declared.
    def wrote(name)
      earlier = report.dig(:contracts, name.to_sym)
      earlier if earlier && earlier[:written]
    end

    private def conformance
      @observed ||= begin
        path = File.join(run.folder, "observations.json")
        stop("no conformance ran") unless File.file?(path)
        seen = JSON.parse(File.read(path))
        stop(seen.fetch("unresolved")) if seen["unresolved"]
        expected = JSON.parse(JSON.generate(@contract.plan(run.lock, run.cache, run.root)))
        raise "#{@contract.name}: the conformance ran on other sources than this run's" unless seen.slice("lock", "sources") == expected.slice("lock", "sources")
        raise "#{@contract.name}: the conformance answered another question than this run's" unless seen["asked"] == expected["asked"]
        seen.fetch("seen")
      end
    end

    # What the contract asks its conformance about this application
    # (`asks`), by the file each question is read from, as JSON holds it.
    def asked = @asked ||= JSON.parse(JSON.generate(@contract.asked(run.root)))

    def add(signatures) = @added << signatures

    # The models, at a place that hands them on. Before the schema render
    # each is the model as the scan read it: a contract there says what a
    # reader gives that the scan left (`gives`), and the render writes
    # the readers after the last contract. What `add` adds comes after
    # the classes of the models.
    #
    # In the model query stage each is the sheet of a model that gets a
    # query interface: a contract there puts keys and members on the
    # sheets (`key`, `member`), says what it found for a model (`found`),
    # and the chain writes the sheets after the last contract. What `add`
    # adds comes before the interfaces that the sheets give.
    #
    # What a contract said of a model cannot be taken back. So the
    # contract stops here when a file it stands on does not stand on this
    # lock, and it asks its conformance (`observed`) before it says the
    # first thing of a model.
    def models
      handed = run.models or raise "#{@contract.name}: the pipeline hands on no models at this place (stage ..., models:)"
      sources unless @contract.premises.empty? && @contract.parts.empty?
      handed
    end

    # How much was said of the models, to see whether this contract said
    # something.
    private def entries = (run.models || []).sum(&:entries)

    # The files as the checker reads them at this contract: the checked
    # files with the notes that the stages and contracts before put in
    # them, and the notes of this contract so far.
    def checked
      handed = run.checked or raise "#{@contract.name}: the pipeline hands on no checked files at this place (stage ..., checked:)"
      @annotations.empty? ? handed : Contracts.annotated(handed, @annotations)
    end

    # Whether one line of a checked file can take a note: nothing but
    # space follows the column, a byte of the line as Prism counts it. A
    # line that ends in a comment takes none, and neither does a line that
    # this contract put a note in, so two facts about one line give one
    # note.
    def takes_note?(path, line, after:)
      source = checked.fetch(path) { raise ArgumentError, "#{@contract.name}: #{path} is not a checked file" }
      text = source.lines.fetch(line - 1) { raise ArgumentError, "#{@contract.name}: #{path} has no line #{line}" }
      text.byteslice(after..).to_s.strip.empty?
    end

    # Puts a note for the checker at the end of one line of a checked
    # file: a type assertion (`#: T`) or an annotation (`# @type ...`).
    # The note is a comment, so it moves no line and no column, and the
    # checker of the stages after this contract reads it. Whether the
    # line can take the note is the contract's to see first
    # (`takes_note?`): the line may end in a comment already. The report
    # holds the notes as `annotations`.
    def annotate(path, line, note)
      raise ArgumentError, "#{@contract.name}: a note for the checker is one comment, not #{note.inspect}" unless note.match?(/\A#[^\r\n]+\z/)
      source = checked.fetch(path) { raise ArgumentError, "#{@contract.name}: #{path} is not a checked file" }
      raise ArgumentError, "#{@contract.name}: #{path} has no line #{line}" unless line.is_a?(Integer) && line.between?(1, source.lines.size)
      @annotations << { path:, line:, note: }
    end

    # What one reader gives once its record is saved, where the reader's
    # own type says more: the reader of a NOT NULL column is written with
    # nil, because a record from `new` gives nil, and a saved record
    # gives none. `written:` is the type the reader is written with,
    # `gives:` the type a saved record gives, and `because:` the fact of
    # this application that makes it so, in one sentence.
    #
    # The contract adds no signature by this, and the signatures keep
    # the nil. The pipeline writes a second text from them, the saved
    # world (pipeline/saved_world.rb): the class holds the reader as a saved
    # record gives it, and a record that may not be saved yet has a
    # type of its own that keeps the nil. It checks the application
    # against both texts, and an error that passes in the second is
    # listed apart. A reader that the signatures at the end write with
    # another type than `written:` is left as it is there. The report
    # holds the readers as `saved`.
    def when_saved(owner, reader, written:, gives:, because:)
      types = [written, gives].map { RBS::Parser.parse_type(_1)&.to_s }
      raise ArgumentError, "#{@contract.name}: #{owner}##{reader} gives #{gives} once saved, which is the type it is written with" if types.uniq.one?
      @saved << { owner: "::#{owner.delete_prefix('::')}", reader: reader.to_s, written: types.first, gives: types.last, because: }
    end

    # Facts of this run for the report: what was typed, and what was left.
    def note(**facts) = @notes.merge!(facts)

    # Ends the contract for this run with nothing added, and the reason.
    def stop(reason)
      @stopped = reason
      throw :stopped
    end

    # The evidence of the files the contract stands on. The run stops
    # here when one of them does not stand on this lock.
    def sources
      @sources ||= @contract.sources(run.lock, run.cache, standing) || stop("missing matching source of #{@contract.premises.keys.join(', ')}")
    end

    # Whether the lines of one part of the contract (`stands_on ...,
    # part:`) stand on this lock.
    def part?(name)
      raise ArgumentError, "#{@contract.name} has no part named #{name}" unless @contract.parts.key?(name)
      standing.key?(name)
    end

    private def standing = @standing ||= @contract.standing(run.lock, run.cache)

    def result
      raise "#{@contract.name} stopped (#{@stopped}) after it said something of a model" if @stopped && entries != @entries
      return [run.text, @notes.merge(unresolved: @stopped)] if @stopped
      return [run.text, @notes] if @added.empty? && text == run.text && @annotations.empty? && @saved.empty? && entries == @entries
      # A contract may not add a line that its premises do not hold.
      catch(:stopped) { sources } unless @contract.premises.empty? && @contract.parts.empty?
      return [run.text, @notes.merge(unresolved: @stopped)] if @stopped
      report = @notes.merge(written: true)
      report[:observations] ||= @observed if @observed
      report[:sources] = @sources if @sources
      report[:parts] = standing.keys unless @contract.parts.empty?
      report[:annotations] = @annotations unless @annotations.empty?
      report[:saved] = @saved unless @saved.empty?
      assumptions = (@contract.assumptions + @contract.gives.flat_map { _1.fetch(:assumes, []) }).uniq
      report[:assumptions] = assumptions unless assumptions.empty?
      [text + @added, report]
    end
  end

  # Signatures as written, for a question about one declaration.
  class Written
    def initialize(text)
      @declarations = RBS::Parser.parse_signature(text).last
    end

    # The members of one class or module, by its full name, also where it is
    # declared inside a module (`module ::A` with `class B` in it is `A::B`).
    def members(owner) = named("::#{owner.delete_prefix('::')}", @declarations, "").flat_map(&:members)

    # Every declaration of a method of one class or module: of one kind
    # (`:instance` or `:singleton`), or of any kind with none named.
    def methods(owner, name, kind: nil)
      members(owner).select { _1.is_a?(RBS::AST::Members::MethodDefinition) && _1.name == name.to_sym && (kind.nil? || _1.kind == kind) }
    end

    # Each overload of a method of one class or module, as RBS prints it,
    # over every declaration of the method.
    def overloads(owner, name, kind: nil) = methods(owner, name, kind:).flat_map(&:overloads).map { _1.method_type.to_s }

    # What a method returns, as RBS prints it, where the class or module
    # declares the method once with one overload; nil for any other, so a
    # certificate that holds a return to a value fails on a second one.
    def returns(owner, name, kind: nil)
      declared = methods(owner, name, kind:)
      declared.first.overloads.first.method_type.type.return_type.to_s if declared.one? && declared.first.overloads.one?
    end

    # The superclass of a class as the signatures declare it, by the
    # class's full name: nil where no declaration names one, and where
    # nothing declares the class.
    def superclass(name) = (@superclasses ||= DeclaredSuperclasses.in(@declarations))[name.delete_prefix("::")]

    # The alternatives of each type alias of a module, by the alias's name.
    def aliases(owner)
      members(owner).grep(RBS::AST::Declarations::TypeAlias).to_h do |entry|
        [entry.name.to_s, entry.type.respond_to?(:types) ? entry.type.types.map(&:to_s) : [entry.type.to_s]]
      end
    end

    # The names of the classes and modules that declare a method, by kind.
    def declaring(name, kind)
      @declarations.select { |entry| entry.respond_to?(:members) && entry.members.any? { _1.is_a?(RBS::AST::Members::MethodDefinition) && _1.name == name && _1.kind == kind } }
        .map { _1.name.to_s.delete_prefix("::") }.uniq
    end

    private def named(name, declarations, outer)
      declarations.select { _1.respond_to?(:members) && _1.respond_to?(:name) }.flat_map do |entry|
        full = entry.name.absolute? ? entry.name.to_s : "#{outer}::#{entry.name}"
        inner = named(name, entry.members, full)
        full == name ? [entry, *inner] : inner
      end
    end

    def alias?(name) = @declarations.any? { |entry| entry.is_a?(RBS::AST::Declarations::Module) && entry.members.grep(RBS::AST::Declarations::TypeAlias).any? { "#{entry.name}::#{_1.name}" == name } }
  end

  # What a contract's `examples` gets: one line of Ruby a use, with the
  # types of its values and the type the use is held to. The probe writes
  # the class, and knows which line each use is on.
  class Probe
    MISMATCH = "Ruby::MethodBodyTypeMismatch"

    def initialize(name)
      @name = name
      @uses = []
      @ruby = +""
      @rbs = +""
      @superclass = nil
    end

    # The class that the probe's class inherits from, for uses that are
    # calls of its own methods, such as an assertion in a test case.
    def inherits(superclass) = @superclass = superclass.delete_prefix("::")

    # A use that the signatures must take: the expression has this type.
    def accepts(expression, as:, **values) = @uses << [expression, values, as, nil]

    # A use that the checker must refuse. With `as:` alone, the expression
    # does not have that type; `because:` names another diagnostic, such
    # as a value that no overload takes.
    def refuses(expression, as: "void", because: MISMATCH, **values) = @uses << [expression, values, as, because]

    # More declarations that the uses need, such as a class that inherits.
    def with(ruby:, rbs:)
      @ruby << ruby
      @rbs << rbs
    end

    def run(signature)
      return 0 if @uses.empty?
      head = @ruby.lines.size + 1
      ruby = "#{@ruby}class #{@name}Probe#{" < #{@superclass}" if @superclass}\n" + @uses.each_with_index.map { |(expression, values), index| "  def use_#{index}(#{values.keys.join(', ')}) = #{expression}\n" }.join + "end\n"
      # The type is in parentheses, so a union needs none where it is written.
      rbs = "#{@rbs}class #{@name}Probe#{" < ::#{@superclass}" if @superclass}\n" + @uses.each_with_index.map { |(_, values, type), index| "  def use_#{index}: (#{values.values.join(', ')}) -> (#{type})\n" }.join + "end\n"
      seen = ::Pipeline::Chain.measure({ "app/#{@name.gsub(/([a-z])([A-Z])/, '\1_\2').downcase}_probe.rb" => ruby }, signature + rbs)[:diagnostics]
      expected = @uses.each_with_index.filter_map { |(_, _, _, refused), index| [head + 1 + index, refused] if refused }
      unless seen.map { _1.values_at(:line, :id) }.sort == expected.sort
        raise "#{@name}: the checker did not refuse exactly the uses that must be refused.\n#{ruby}#{seen.map { "  line #{_1[:line]}: #{_1[:id]} #{_1[:message]}" }.join("\n")}"
      end
      expected.size
    end
  end

  # What a contract's `certify` gets: the Lean file of one run. Each
  # `decide` is one statement that Lean must find true, about values that
  # the contract decoded from the report and the written signatures.
  class Lean
    # `others` are the contracts named with `certifies_with`: their models
    # are imported and not opened, so a name of one never hides a name of
    # the contract's own model.
    def initialize(model, others = [])
      @others = others.to_h { [_1, _1.split("_").map(&:capitalize).join] }
      @lines = ["import #{model}", *@others.values.map { "import #{_1}" }, "open Sigfactory.#{model}"]
      @count = 0
    end

    # A name of the model of another contract, for `decide` or `state`.
    def of(contract, name)
      model = @others.fetch(contract) { raise "The head of the contract does not say `certifies_with #{contract.inspect}`" }
      "Sigfactory.#{model}.#{name}"
    end

    # How a theorem of this file is decided: the kernel runs the checker.
    # Plain `decide` runs it in the elaborator first, which stops at a
    # depth that a long list or a long string passes, so a theorem held or
    # failed by the size of the application: a model with 48 columns, or
    # one writer whose type is 120 characters. The kernel has no such
    # depth, and it is what checks the proof either way. A higher depth
    # for the elaborator was refused, because a larger application passes
    # that too.
    DECIDED = "by decide +kernel"

    # `checker arguments = true`, for Lean to decide. `via` names a lemma
    # of the model that the checker decides the same as another one over
    # the same values, such as one that compares names as numbers
    # (shared/Names.lean): the kernel decides that one, and the statement
    # stays the checker's.
    def decide(checker, *arguments, about: nil, via: nil)
      @lines << "/-- #{about} -/" if about
      proof = via ? "by rw [← #{via}]; decide +kernel" : DECIDED
      @lines << "theorem emitted_#{@count} : #{checker} #{arguments.join(' ')} = true := #{proof}"
      @count += 1
    end

    # A statement that a theorem of the model proves for values of this
    # run, where `decide` cannot: `by` is the proof term, such as the
    # theorem's name with its arguments.
    def state(statement, by:, about: nil)
      @lines << "/-- #{about} -/" if about
      @lines << "theorem emitted_#{@count} : #{statement} := #{by}"
      @count += 1
    end

    # A string of Lean. A text that would need an escape is not one this
    # file can hand over as it is.
    def word(text)
      raise "Not a plain name: #{text.inspect}" unless text.match?(/\A[ -~]+\z/) && !text.match?(/["\\]/)
      "\"#{text}\""
    end

    # A string of Lean, escaping quotes and backslashes for printable ASCII
    # texts such as RBS types that contain string literals (for example enum unions).
    def string(text)
      raise "Not printable ASCII: #{text.inspect}" unless text.match?(/\A[ -~]*\z/)
      "\"#{text.gsub("\\", "\\\\\\\\").gsub('"', '\\"')}\""
    end

    # A constructor of the model, such as `.minute`, from a plain name.
    # A name that Ruby writes with underscores is the same name as Lean
    # writes it: `read_only` is `.readOnly`.
    def tag(name)
      raise "Not a name of Lean: #{name.inspect}" unless name.to_s.match?(/\A[a-z][A-Za-z0-9_]*\z/)
      ".#{name.to_s.gsub(/_+([A-Za-z0-9])/) { Regexp.last_match(1).upcase }}"
    end

    def words(texts) = list(texts.map { word(_1) })
    def tags(names) = list(names.map { tag(_1) })
    def list(items) = "[#{items.join(', ')}]"
    def tuple(*items) = "(#{items.join(', ')})"
    def record(**fields) = "{ #{fields.map { "#{_1} := #{_2}" }.join(', ')} }"

    def text = @lines.join("\n") + "\n"
  end
end
