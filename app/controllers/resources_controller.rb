# frozen_string_literal: true

# controller for the Resource class
class ResourcesController < ApplicationController
  require 'will_paginate/array'

  unless Rails.env.preview?
    http_basic_authenticate_with name: Rails.application.credentials.import['name'],
                                 password: Rails.application.credentials.import['password'], only: ['import']
  end

  def alias
    @resource = SearchResult.displayed.find_by(alias: params[:alias])
    raise ActionController::RoutingError, 'Not Found' unless @resource

    redirect_to "/items/#{@resource.slug}"
  end

  def show
    @resource = scoped_resources.find_by(slug: params[:id]) || scoped_resources.find(params[:id])
    path = own_page_path(@resource)
    redirect_to path if path
  end

  def index
    populate_resources

    respond_to do |format|
      format.html
      format.rss do
        @resources = scoped_resources.rss
        render layout: false
      end
    end
  end

  def search
    search_string = params[:search_string].to_s
    page = params[:page] ? params[:page].to_i : 1
    @search = search_string

    @resources = SearchResult.search(@search)
    @total = @resources.size
    @resources = @resources.paginate(page:, per_page: (params[:view] == 'all' ? @total : 25))
    render 'index'
  end

  def authors
    @authors = Author.displayed.order('alphabetized_name ASC, first_name ASC')
    @page = Page.displayed.find_by(name: 'Contributors')
  end

  private

  # filters, in the order that decides session[:path] when more than one is given
  FILTER_KINDS = %w[topic category author track].freeze

  # pages, events and blog posts have their own URLs; /items/<slug> redirects there
  def own_page_path(resource)
    prefix = { Page => 'pages', Event => 'events', BlogPost => 'blog_posts' }
             .find { |klass, _| resource.is_a?(klass) }&.last
    "/#{prefix}/#{resource.slug}" if prefix
  end

  def populate_resources
    set_filters

    set_resources
    @resources = if @latest
                   @resources.distinct.order('published_at desc')
                 else
                   @resources.standard_scope
                 end
    paginate_resources
  end

  def paginate_resources
    @total = @resources.size
    @resources = if params[:view] != 'all'
                   @resources.paginate(page: @page_num, per_page: 75)
                 else
                   @resources.paginate(page: @page_num, per_page: @resources.size)
                 end
  end

  def set_resources
    @resources = scoped_resources.where.not(type: 'Page')

    @resources = scoped_resources.with_topic(@topic) if @topic
    @resources = scoped_resources.with_category(@category) if @category
    @resources = scoped_resources.with_author(@author) if @author
  end

  def set_filters
    set_associations

    @page_num = params[:page] ? params[:page].to_i : 1
    @latest = params[:recent].to_s == 'true'
  end

  # sets @topic / @category / @author / @track from the params, and remembers the first one
  # (in FILTER_KINDS order) in session[:path] for the breadcrumb
  def set_associations
    FILTER_KINDS.each do |kind|
      next unless params[kind]

      instance_variable_set("@#{kind}", kind.classify.constantize.displayed.find(params[kind]))
    end
    session[:path] = filter_breadcrumb
  end

  def filter_breadcrumb
    kind = FILTER_KINDS.find { |k| instance_variable_get("@#{k}") }
    return unless kind

    item = instance_variable_get("@#{kind}")
    { 'slug' => item.slug, 'name' => item.name, 'method' => kind }
  end
end
