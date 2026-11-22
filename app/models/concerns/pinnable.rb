module Pinnable
  extend ActiveSupport::Concern

  included do
    has_one :pin, as: :pinnable, dependent: :destroy, touch: true
  end
end
