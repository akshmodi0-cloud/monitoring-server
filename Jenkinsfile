// =============================================================================
// Jenkinsfile - alternative to .woodpecker.yml. Use ONE of them, not both.
// Jenkins core is MIT (free). Some plugins have other licenses - check them.
// Put this file at the repository root (or point a Jenkins job at its path).
// =============================================================================
pipeline {
    agent any

    options { timestamps() }

    stages {
        stage('Validate configs') {
            steps {
                script {
                    // promtool runs inside the SAME image Prometheus uses.
                    docker.image('prom/prometheus:v2.53.0').inside {
                        sh 'promtool check config config/prometheus/prometheus.yml'
                        sh 'promtool check rules config/prometheus/rules/alerts.yml'
                        sh 'promtool check rules config/prometheus/rules/etl-alerts.yml'
                    }
                    docker.image('prom/alertmanager:v0.27.0').inside {
                        sh 'amtool check-config config/alertmanager/alertmanager.yml'
                    }
                }
                sh 'docker compose config -q'
            }
        }

        stage('Deploy') {
            steps {
                sh 'docker compose pull'
                sh 'docker compose up -d --remove-orphans'
                sh "docker compose exec -T prometheus wget -q -O /dev/null --post-data='' http://localhost:9090/-/reload"
            }
        }
    }

    post {
        failure {
            echo 'Validation or deploy failed - the previous stack is still running.'
        }
    }
}
