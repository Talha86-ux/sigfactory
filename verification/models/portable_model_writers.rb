# frozen_string_literal: true

require "prism"

# Model.new and create! hand each key to `public_send("#{key}=")`, so the keys
# they take are every writer the model answers, not only its typed columns.
# This reads the writers a model's own class body makes, as untyped fields,
# and says whether that list is the whole of them. A body that includes a
# module, calls a macro not listed here, or inherits from another model may
# add writers this does not see, and then the list is not complete.
module PortableModelWriters
  # Calls in a class body that add no instance writer.
  QUIET = %i[validates validate validates_with validates_associated scope enum accepts_nested_attributes_for
    alias_attribute private protected public attr_reader normalizes serialize primary_abstract_class
    has_many has_one has_and_belongs_to_many belongs_to has_secure_password attr_accessor attr_writer delegate
    default_scope counter_cache encrypts readonly_attribute attr_readonly].freeze
  CALLBACK = /\A(?:before|after|around)_\w+\z/
  VALIDATION = /\Avalidates_\w+_of\z/
  BASES = %w[ApplicationRecord ActiveRecord::Base].freeze
  # Plurals whose singular Active Support may form other than as below. The
  # verifier has no Active Support, so it takes only the plain cases and calls
  # the rest unknown.
  IRREGULAR = /(?:ss|us|is|ies|ses|xes|zes|ves|oes|news|series|species)\z/
  
  def self.singular(name)
    return name.delete_suffix("es") if name.match?(/(?:x|ch|ss|sh)es\z/)
    name.delete_suffix("s") if name.end_with?("s") && !name.match?(IRREGULAR)
  end

  def self.symbols(call)
    (call.arguments&.arguments || []).grep(Prism::SymbolNode).map { _1.unescaped }
  end

  # The application's base class adds writers to every model unless it only
  # marks itself abstract.
  def self.quiet_base?(files)
    text = files["app/models/application_record.rb"]
    return true unless text
    klass = Prism.parse(text).value.statements.body.grep(Prism::ClassNode).first
    return false unless klass
    (klass.body&.body || []).all? do |node|
      case node
      when Prism::CallNode
        node.name == :primary_abstract_class || (node.receiver.is_a?(Prism::SelfNode) && node.name == :abstract_class=)
      when Prism::DefNode then !node.name.end_with?("=")
      else false
      end
    end
  end

  # [fields, complete]: the writers the class body makes that are not already
  # typed, each untyped, and whether they and the typed fields are all of them.
  def self.scan(klass, model, typed, base_quiet)
    fields = {}
    complete = base_quiet && BASES.include?(klass.superclass&.slice)
    model.fetch(:columns).each { |column| fields[column.fetch(:name)] = "untyped" }
    (klass.body&.body || []).each do |node|
      case node
      when Prism::DefNode
        fields[node.name.to_s.delete_suffix("=")] = "untyped" if !node.receiver && node.name.end_with?("=")
      when Prism::CallNode
        if node.receiver
          complete &&= node.receiver.is_a?(Prism::SelfNode) && node.name.end_with?("=")
          next
        end
        name = node.name
        case name
        when :attr_accessor, :attr_writer
          symbols(node).each { fields[_1] = "untyped" }
        when :has_secure_password
          attribute = symbols(node).first || "password"
          [attribute, "#{attribute}_confirmation", "#{attribute}_challenge"].each { fields[_1] = "untyped" }
        when :belongs_to, :has_one
          symbols(node).first(1).each { fields[_1] = "untyped" }
        when :has_many, :has_and_belongs_to_many
          symbols(node).first(1).each do |association|
            fields[association] = "untyped"
            one = singular(association)
            one ? fields["#{one}_ids"] = "untyped" : complete = false
          end
        when :delegate
          complete &&= symbols(node).none? { _1.end_with?("=") }
        else
          complete &&= QUIET.include?(name) || name.match?(CALLBACK) || name.match?(VALIDATION)
        end
      when Prism::ConstantWriteNode, Prism::ClassVariableWriteNode, Prism::ClassNode, Prism::ModuleNode
        next
      else
        complete = false
      end
    end
    [fields.reject { |key, _| typed.key?(key) }, complete]
  end
end

module PortableModelWriters
  # The instance methods Active Record's macros define on a model, by the
  # name the macro is given. A contract that declares the model and does not
  # type one of them would refuse it.
  def self.generated(klass)
    (klass.body&.body || []).grep(Prism::CallNode).reject(&:receiver).flat_map do |call|
      first = symbols(call).first
      case call.name
      when :belongs_to, :has_one
        next [] unless first
        [first, "#{first}=", "build_#{first}", "create_#{first}", "create_#{first}!", "reload_#{first}", "reset_#{first}"] +
          (call.name == :belongs_to ? ["#{first}_changed?", "#{first}_previously_changed?"] : [])
      when :has_many, :has_and_belongs_to_many
        next [] unless first
        one = singular(first)
        [first, "#{first}=", *(["#{one}_ids", "#{one}_ids="] if one)]
      when :attr_accessor then symbols(call).flat_map { [_1, "#{_1}="] }
      when :attr_reader then symbols(call)
      when :attr_writer then symbols(call).map { "#{_1}=" }
      when :has_secure_password
        attribute = first || "password"
        ["#{attribute}=", "#{attribute}_confirmation=", "#{attribute}_challenge=", "authenticate_#{attribute}",
          *(["authenticate"] if attribute == "password")]
      else []
      end
    end.uniq
  end
end
