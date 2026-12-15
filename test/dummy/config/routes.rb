Rails.application.routes.draw do
  scope "(:locale)", locale: /en|pt-BR/ do
    rails_platform_routes
    get "about" => "pages#about"
    resource :account, only: :show
    root "home#show"
  end
end
