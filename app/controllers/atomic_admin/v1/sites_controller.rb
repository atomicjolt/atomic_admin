module AtomicAdmin::V1
  class SitesController < AdminController
    include AtomicAdmin::Filtering

    allowed_search_columns %w[url]
    allowed_sort_columns %w[url]

    secret_attributes :oauth_secret

    def index
      @sites = Site.all
      sites, meta = filter(@sites)
      render json: { sites: json_for_collection(sites), meta: }
    end

    def create
      @site = Site.create!(create_params)
      render json: { site: json_for(@site) }
    end

    def update
      @site = Site.find(params[:id])
      @site.update!(secret_params(update_params))
      render json: { site: json_for(@site) }
    end

    def destroy
      @site = Site.find(params[:id])

      if @site.destroy
        render json: { site: json_for(@site) }
      else
        render json: { errors: @site.errors }, status: 422
      end
    end

    protected

    def json_for(site)
      filter_secrets(site.as_json)
    end

    def create_params
      params.require(:site).permit!
    end

    def update_params
      params.require(:site).permit!
    end
  end
end
