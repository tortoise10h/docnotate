class HomeController < ApplicationController
  def index
    @recent_documents = Document.recently_opened.limit(5)
    @pins = Pin.ordered.includes(pinnable: :document)
    @editor_preference = AppSetting.get("editor_application")
  end
end
