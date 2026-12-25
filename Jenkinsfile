// The same steps as .gitlab-ci.yml. Both call the scripts in ci/, so a step can
// also be run by hand.
pipeline {
  agent any

  options {
    disableConcurrentBuilds()
    timeout(time: 30, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  triggers { pollSCM('* * * * *') } // a webhook would replace this on a reachable Jenkins

  parameters {
    choice(
      name: 'ACTION', choices: ['build', 'promote'],
      description: 'build: test, build and deploy to dev. promote: copy the dev version to prod.')
  }

  environment {
    BY_BOT = sh(script: 'git log -1 --format=%ae | grep -qx ci-bot@example.com', returnStatus: true)
  }

  stages {
    stage('Build and deploy to dev') {
      when {
        // A push made by set-image.sh only changes a tag; building it again would loop.
        expression { params.ACTION != 'promote' && env.BY_BOT != '0' }
      }
      stages {
        stage('Check') {
          parallel {
            stage('Test') { steps { sh 'ci/test.sh' } }
            stage('Validate manifests') { steps { sh 'ci/validate.sh' } }
          }
        }
        stage('Build image') { steps { sh 'ci/build.sh' } }
        stage('Scan image') { steps { sh 'ci/scan.sh' } }
        stage('Push image') { steps { sh 'ci/push.sh' } }
        stage('Deploy to dev') {
          environment { GITOPS = credentials('gitops') }
          steps { sh 'GITOPS_USER=$GITOPS_USR GITOPS_PASSWORD=$GITOPS_PSW ci/set-image.sh dev' }
        }
      }
    }

    stage('Promote to prod') {
      when { expression { params.ACTION == 'promote' } }
      environment { GITOPS = credentials('gitops') }
      steps { sh 'GITOPS_USER=$GITOPS_USR GITOPS_PASSWORD=$GITOPS_PSW ci/set-image.sh prod --from dev' }
    }
  }
}
