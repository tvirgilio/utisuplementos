terraform {
  required_version = ">= 1.6.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.5"
    }
  }

  # ---------------------------------------------------------------------------
  # Backend remoto no GCS (obrigatório para rodar no GitHub Actions, para o
  # state sobreviver entre execuções).
  #
  # O bucket é criado pelo scripts/bootstrap-gcp.sh. Depois:
  #
  #   cp backend.hcl.example backend.hcl     # ajuste o nome do bucket
  #   terraform init -backend-config=backend.hcl
  #
  # No GitHub Actions os valores vêm de vars.TF_STATE_BUCKET / TF_STATE_PREFIX.
  # ---------------------------------------------------------------------------
  backend "gcs" {}
}
