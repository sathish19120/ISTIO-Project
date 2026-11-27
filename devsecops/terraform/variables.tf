variable "kubeconfig_path" {
  type        = string
  description = "Path to the Jenkins-bound kubeconfig file. File content is not stored as a resource."
}

variable "kube_context" {
  type        = string
  description = "The exact local learning-cluster context."
}

variable "namespace" {
  type    = string
  default = "meshshop-cicd"
  validation {
    condition     = var.namespace == "meshshop-cicd"
    error_message = "This learning kit manages only meshshop-cicd."
  }
}

variable "stable_image" {
  type        = string
  description = "Previously verified image, addressed by registry digest."
  validation {
    condition     = can(regex("@sha256:[a-f0-9]{64}$", var.stable_image))
    error_message = "Use an immutable image digest, not a mutable tag."
  }
}

variable "candidate_image" {
  type        = string
  description = "Newly scanned image, addressed by registry digest."
  validation {
    condition     = can(regex("@sha256:[a-f0-9]{64}$", var.candidate_image))
    error_message = "Use an immutable image digest, not a mutable tag."
  }
}

variable "stable_revision" {
  type = string
}

variable "candidate_revision" {
  type = string
}

variable "candidate_failure_mode" {
  type    = string
  default = "none"
  validation {
    condition     = contains(["none", "error", "slow"], var.candidate_failure_mode)
    error_message = "Choose none, error or slow."
  }
}
