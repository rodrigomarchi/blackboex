defmodule BlackboexWeb.KnowledgeLive.Starters do
  @moduledoc "Collections that most projects need, to start from."

  @starters [
    %{
      id: "help",
      name: "Help for customers",
      icon: "hero-lifebuoy",
      color: "accent-emerald",
      about: "What customers ask, answered in a chat",
      description: "Rules, prices and answers for the customers of the company."
    },
    %{
      id: "company",
      name: "Rules of the company",
      icon: "hero-building-office-2",
      color: "accent-sky",
      about: "Holidays, expenses and how things are done",
      description: "The rules of the company for the people who work in it."
    },
    %{
      id: "manuals",
      name: "Product manuals",
      icon: "hero-wrench-screwdriver",
      color: "accent-violet",
      about: "How to install, use and repair each product",
      description: "The manuals of the products: installation, use and repair."
    },
    %{
      id: "contracts",
      name: "Contracts",
      icon: "hero-scale",
      color: "accent-rose",
      about: "What was agreed with each one, and until when",
      description: "The contracts with customers and suppliers."
    }
  ]

  @spec all() :: [map()]
  def all, do: @starters

  @spec get(String.t() | nil) :: map() | nil
  def get(id), do: Enum.find(@starters, &(&1.id == id))
end
