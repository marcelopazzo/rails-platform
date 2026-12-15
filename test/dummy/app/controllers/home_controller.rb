class HomeController < ApplicationController
  def show
    render plain: "Hello #{current_user.email_address}"
  end
end
