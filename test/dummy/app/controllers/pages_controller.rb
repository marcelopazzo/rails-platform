# A public page, like a host's landing page.
class PagesController < ApplicationController
  allow_unauthenticated_access

  def about
    render plain: authenticated? ? "about (signed in)" : "about"
  end
end
