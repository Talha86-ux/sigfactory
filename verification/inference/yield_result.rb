# frozen_string_literal: true
require "prism"

module YieldResult
  module_function

  # On normal completion, File.open returns the result of its block.
  # The final yield forwards a keyword record to a positional block.
  def derive(fn)
    params = fn.parameters
    return unless params && params.requireds.one? && Prism::RequiredParameterNode === params.requireds.first
    param = params.requireds.first.name
    return unless fn.body.body.one?
    open = fn.body.body.first
    return unless Prism::CallNode === open && open.name == :open && !open.safe_navigation? &&
      Prism::ConstantReadNode === open.receiver && open.receiver.name == :File &&
      open.arguments&.arguments&.one? && Prism::BlockNode === open.block
    block = open.block
    return unless Prism::BlockParametersNode === block.parameters && block.parameters.locals.empty?
    args = block.parameters.parameters
    return unless args && args.compact_child_nodes.one? && Prism::RequiredParameterNode === args.requireds.first
    file = args.requireds.first.name
    return if file == param
    return unless Prism::StatementsNode === block.body && block.body.body.one?
    last = block.body.body.first
    return unless Prism::YieldNode === last && last.arguments&.arguments&.one?
    record = last.arguments.arguments.first
    return unless Prism::KeywordHashNode === record
    fields = {}
    record.elements.each do |entry|
      return unless Prism::AssocNode === entry && Prism::SymbolNode === entry.key &&
        Prism::LocalVariableReadNode === entry.value
      name = entry.key.unescaped
      return unless /\A[a-z][a-z_0-9]*\z/.match?(name) && !fields.key?(name)
      fields[name] = {file=>"::File",param=>"Input"}[entry.value.name] or return
    end
    return unless fields.values.sort == ["::File","Input"]
    # Reject rebinding (including ||=), splats, and control transfers in the path.
    return if open.arguments.breadth_first_search do |n|
      !%i[arguments_node call_node constant_read_node interpolated_string_node string_node
          embedded_statements_node statements_node local_variable_read_node].include?(n.type)
    end
    shape = fields.map { |k,v| "#{k}: #{v}" }.join(", ")
    {before:"(untyped #{param}) ?{ (?) -> untyped } -> untyped",
      signature:"[Input, Result] (Input #{param}) ?{ ({ #{shape} }) -> Result } -> Result",
      fields:,open:open.location.start_offset,yield_at:last.location.start_offset,
      assumes:"standard File.open(path) yields File, returns normal block result; stable locals, positional record consumers, no non-local exit; absent block raises"}
  end
end
