# frozen_string_literal: true

# A way to build the errors of a record with none yet, prepended to the
# class's singleton: its methods run on the class.
module BlankErrors
  def blank_for(base)
    new(base)
  end
end

ActiveModel::Errors.singleton_class.prepend BlankErrors
