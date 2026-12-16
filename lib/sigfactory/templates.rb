# frozen_string_literal: true
# rbs_inline: enabled

require "digest"
require_relative "contracts"

module Sigfactory
  # The app's templates as the checker reads them. Each template the booted
  # app compiled is a method body in the view class of its controller or
  # mailer, as Action View makes it a method of a view. The text keeps the
  # template's lines: line 1 opens the class and the method and then holds
  # the template's own line 1, so only the columns of line 1 move. Pure:
  # the facts in, texts and paths out. It knows nothing of the checker.
  module Templates
    # The view of a template that no one controller or mailer owns, such
    # as a layout of mailers or a partial in a shared folder: what every
    # view of the app answers.
    ANY = "::Sigfactory::AnyView" #: String

    # The namespace of the view classes of the owners.
    VIEWS = "::Sigfactory::Views" #: String

    # The method a template's body is read as. No signature declares it, so
    # its parameters, like the instance variables a template reads, are
    # untyped.
    METHOD = "template" #: String

    # One template as the checker reads it: the template's path, the path
    # the checker reads it at, its text, and how many lines the template's
    # code has.
    Read = Data.define(
      :path, #: String
      :checked, #: String
      :text, #: String
      :lines #: Integer
    )

    # The method a template calls with `partial:` to render a partial into
    # a Turbo Stream. Turbo renders the partial in the view that calls it,
    # so the partial runs in the views of the templates that call it.
    STREAM = "Turbo::StreamsHelper#turbo_stream" #: String

    # The method a template or a controller calls to render a partial by
    # its name, as `render "name"` or `render partial: "name"`. Action View
    # renders the partial with the view that calls it, or with the view of
    # the controller that does, so the partial runs in those views.
    RENDER = "ActionView::Helpers::RenderingHelper#render" #: String

    # The templates of the facts, each with the views the app renders it
    # in. A partial that a template or a controller renders is in their
    # views where a contract sigfactory ships says what RENDER renders and
    # stands in the app, and in the view of no one owner elsewhere. A
    # partial that a template renders only through STREAM is in that
    # template's views where the contract on STREAM stands too. Reflect
    # cannot tell the methods of Action View and Turbo the app runs.
    # @rbs facts: Facts
    # @rbs contracts: Array[Contracts::Contract]
    #: (Facts, Array[Contracts::Contract]) -> Array[Facts::Template]
    def self.viewed(facts, contracts)
      if (why = Contracts.unrendered(contracts, facts.bodies, RENDER))
        return facts.templates.map { _1.unrendering(why) }
      end
      return facts.templates if facts.templates.none?(&:streamed)

      unstreamed = Contracts.unrendered(contracts, facts.bodies, STREAM)
      facts.templates.map do |template|
        next template.streaming unless unstreamed
        next template unless template.owners.empty? && template.streamed&.owners&.any?

        # Only the stream renders it, in views that are not known.
        template.with(streamed: nil, code: nil, unread: "#{unstreamed}, so the views that render it are not known")
      end
    end

    # The namespace of the views a partial of several owners runs in.
    SHARED = "::Sigfactory::Shared" #: String

    # The view class a template of the owners runs in: the owner's view for
    # one, a view of what all of them answer for several, and the view of
    # no one owner for none or for an owner the facts give no view.
    # @rbs owners: Array[String]
    # @rbs views: Array[Facts::View]
    #: (Array[String], Array[Facts::View]) -> String
    def self.view_class(owners, views)
      return ANY if owners.empty? || !owners.all? { |owner| views.any? { _1.owner == owner } }
      return "#{VIEWS}#{owners.first}" if owners.size == 1

      "#{SHARED}::View#{Digest::SHA256.hexdigest(owners.sort.join(" "))[0, 12]}"
    end

    # The Steepfile reads app, not config. Give the checker a virtual
    # file under app and keep the source path for the folder and reports.
    ROUTES = "app/__sigfactory_routes__/" #: String

    # Several verbs or actions may come from the same resources line.
    # @rbs facts: Facts
    #: (Facts) -> Array[Read]
    def self.routes(facts)
      facts.routes.reject(&:reason).group_by(&:path).filter_map do |path, routes|
        next unless path

        lines = Array.new(routes.fetch(0).lines) { [] } #: Array[Array[String]]
        routes.each do |route|
          line = route.line or next
          lines.fetch(line - 1) << "#{route.controller}.new.#{route.action}"
        end
        text = lines.map { _1.join("; ") }.join("\n")
        Read.new(path:, checked: "#{ROUTES}#{path}.rb", text: "#{text}\n", lines: lines.size)
      end
    end

    # Every template the app compiled, as the checker reads it. The checker
    # reads a Ruby file only, so the path it reads a template at ends with
    # ".rb", and no file of the app is at that path: the text is handed to
    # the checker, never written into the app.
    # @rbs facts: Facts
    # @rbs contracts: Array[Contracts::Contract]
    #: (Facts, Array[Contracts::Contract]) -> Array[Read]
    def self.read(facts, contracts)
      viewed(facts, contracts).filter_map do |template|
        code = template.code or next
        header = "class #{view_class(template.owners, facts.views)}; def #{METHOD}(#{parameters(template.locals, code)}); #{undeclared(template.undeclared_locals)}"
        Read.new(path: template.path, checked: "#{template.path}.rb", text: "#{header}#{code}\nend; end\n", lines: [code.lines.size, 1].max)
      end
    end

    # The parameters Action View gives the method of a template: the locals
    # by name, and those a strict locals comment names besides. The comment
    # can span lines; it goes on line 1, so it is joined into one.
    # Steep tries to narrow the block at block_given? and stops when
    # its name is _. Where the template cannot read that name, leave
    # the block anonymous and keep the first line's columns with a space.
    # @rbs locals: String?
    # @rbs code: String
    #: (String?, String) -> String
    def self.parameters(locals, code)
      named = locals&.gsub(/\s*\n\s*/, " ")&.strip
      anonymous = code.include?("block_given?") && !code.match?(/\b_\b/) && !named&.match?(/\b_\b/)
      block = anonymous ? "& " : "&_"
      return "local_assigns, output_buffer, #{block}" if named.nil? || named.empty?

      named.include?("&") ? "local_assigns, output_buffer, #{named}" : "local_assigns, output_buffer, #{named}, #{block}"
    end

    # The locals of a partial with no strict locals, as Action View makes
    # them from what a render passes: each read from local_assigns, which
    # no signature types, so each is untyped.
    # @rbs names: Array[String]?
    #: (Array[String]?) -> String
    def self.undeclared(names)
      (names || []).map { "#{_1} = local_assigns[:#{_1}]; " }.join
    end

    # What a diagnostic in a template says when its line is not the
    # template's: a handler can write code of its own for one element and
    # put it on a later line, as Slim does when it merges attributes.
    MOVED = "The template's handler wrote this code; its line in the template is not known." #: String

    # Whose the code is at a place the checker gave in the text it read, by
    # the name that starts there: the template's on that line (:line) when
    # the same line of the template writes the name, the template's on some
    # other line (:file) when another line does, and the handler's own
    # (:handler), such as its output buffer, when the template never writes
    # it. A handler keeps the line of the code a template writes.
    # @rbs read: Read
    # @rbs source: String
    # @rbs line: Integer
    # @rbs column: Integer
    #: (Read, String, Integer, Integer) -> (:line | :file | :handler)
    def self.written(read, source, line, column)
      return :line if read.checked.start_with?(ROUTES)

      name = read.text.lines[line - 1]&.[](column..)&.[](/\A[@$]*[A-Za-z_][A-Za-z0-9_]*[?!]?/) or return :handler
      word = /(?<![A-Za-z0-9_@$])#{Regexp.escape(name)}(?![A-Za-z0-9_])/
      return :line if source.lines[line - 1]&.match?(word)

      source.match?(word) ? :file : :handler
    end

    # The template's own place for a place the checker gave in the text it
    # read: the same line, which the handler kept, and column 0, because
    # the handler's Ruby has columns of its own. A place past the last line
    # of the template, in the ends put after it, is the last line.
    # @rbs read: Read
    # @rbs line: Integer
    #: (Read, Integer) -> [Integer, Integer]
    def self.place(read, line)
      [[line, read.lines].min, 0]
    end
  end
end
