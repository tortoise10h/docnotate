class PinsController < ApplicationController
  def destroy
    @pin = Pin.find(params[:id])
    @pinnable = @pin.pinnable
    @pin.destroy!
    @pins = Pin.ordered.includes(pinnable: :document)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back_or_to root_path }
    end
  end
end
