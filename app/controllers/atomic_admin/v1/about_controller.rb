module AtomicAdmin::V1
  # Which versions this backend runs, plus anything the app adds with
  # AtomicAdmin.about. Skipper shows it on the backend's About tab.
  class AboutController < AdminController
    def show
      render json: { about: AtomicAdmin.about_list }
    end
  end
end
