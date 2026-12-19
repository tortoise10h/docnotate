module ApplicationHelper
  include Pagy::Frontend

  def page_title(title = nil)
    [ title.presence, "Docnotate" ].compact.join(" · ")
  end
end
