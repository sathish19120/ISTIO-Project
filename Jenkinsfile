pipeline {
  agent { label 'windows-docker' }
  options {
    skipDefaultCheckout(true)
    disableConcurrentBuilds()
    timestamps()
    timeout(time: 45, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
  }
  triggers { pollSCM('H/5 * * * *') }
  parameters {
    string(name: 'IMAGE_REPO', defaultValue: 'docker.io/sathishsiddamsetty/mesh-shop', description: 'Your public Docker Hub image repository')
    string(name: 'KUBE_CONTEXT', defaultValue: 'docker-desktop', description: 'Exact learning-cluster context available in the kubeconfig credential')
    string(name: 'STATE_ROOT', defaultValue: 'C:/JenkinsData/meshshop', description: 'Persistent private state directory outside the workspace')
    string(name: 'PYTHON_BASE', defaultValue: 'python:3.12-alpine', description: 'Base image to scan; replace with a reviewed digest for reproducibility')
    string(name: 'CANARY_HOLD_SECONDS', defaultValue: '10', description: 'Pause at each traffic step for the local demo, from 0 to 120 seconds')
    choice(name: 'DEMO_FAILURE_MODE', choices: ['none', 'error', 'slow'], description: 'Candidate-only failure demonstration. First build must use none.')
  }
  stages {
    stage('Checkout GitHub') {
  steps {
    deleteDir()
    script {
      def checkoutInfo = checkout scm
      env.GIT_COMMIT = checkoutInfo.GIT_COMMIT
      echo "Building commit: ${env.GIT_COMMIT}"
    }
  }
}
    stage('Check agent tools') {
      steps { powershell '& ./ci/preflight.ps1' }
    }
    stage('Application tests') {
      steps { powershell 'python -m unittest discover -s tests -p "test_*.py" -v; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }' }
    }
    stage('SAST secrets and IaC gates') {
      steps { powershell '& ./ci/security.ps1' }
    }
    stage('Build container image') {
      steps { powershell '& ./ci/build.ps1' }
    }
    stage('Image scan and SBOM') {
      steps { powershell '& ./ci/image-scan.ps1' }
    }
    stage('Publish verified image') {
      steps {
        withCredentials([usernamePassword(credentialsId: 'dockerhub-meshshop', usernameVariable: 'REG_USER', passwordVariable: 'REG_PASS')]) {
          powershell '& ./ci/publish.ps1'
        }
      }
    }
    stage('Terraform and canary release') {
      steps {
        withCredentials([file(credentialsId: 'meshshop-kubeconfig', variable: 'KUBECONFIG')]) {
          powershell '& ./ci/release.ps1'
        }
      }
    }
  }
  post {
    always {
      powershell 'Remove-Item reports/*.raw.json -ErrorAction SilentlyContinue'
      archiveArtifacts artifacts: 'reports/*.json', excludes: 'reports/*.raw.json', allowEmptyArchive: true
      powershell 'Remove-Item reports/image.tar -ErrorAction SilentlyContinue'
    }
  }
}
