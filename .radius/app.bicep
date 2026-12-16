extension radius

param environment string

@secure()
param postgresDbPassword string

@secure()
param registryUsername string

@secure()
param registryPassword string

resource exampleVotingApp 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'example-voting-app'
  properties: {
    environment: environment
  }
}

// Do not change this name. The deploy workflow configures the containerImages Recipe to read it.
resource registryCreds 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'radius-ghcr-registry-creds'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: '.radius/app.bicep'
    data: {
      username: {
        value: registryUsername
      }
      password: {
        value: registryPassword
      }
    }
  }
}

// Redis queue that vote pushes votes onto and worker pops them from.
resource redisCache 'Radius.Data/redisCaches@2025-08-01-preview' = {
  name: 'redis'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'vote/app.py#L21'
  }
}

// PostgreSQL database that worker writes tallies to and result reads them from.
resource postgresDb 'Radius.Data/postgreSqlDatabases@2025-08-01-preview' = {
  name: 'db'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'result/server.js#L20'
    database: 'postgres'
    username: 'postgres'
    password: postgresDbPassword
  }
}

resource voteImage 'Radius.Compute/containerImages@2025-08-01-preview' = {
  name: 'vote-image'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'vote/Dockerfile#L23'
    build: {
      source: 'git::https://github.com/kachawla/example-voting-app.git//vote?ref=63e9150ca17af4ed05880d4245e486481f73fcb4'
      platforms: [
        'linux/amd64'
      ]
    }
  }
  dependsOn: [
    registryCreds
  ]
}

resource voteContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'vote'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'vote/app.py#L13'
    containers: {
      vote: {
        image: voteImage.properties.imageReference
        ports: {
          http: {
            containerPort: 80
          }
        }
      }
    }
  }
  dependsOn: [
    redisCache
  ]
}

resource resultImage 'Radius.Compute/containerImages@2025-08-01-preview' = {
  name: 'result-image'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'result/Dockerfile#L1'
    build: {
      source: 'git::https://github.com/kachawla/example-voting-app.git//result?ref=63e9150ca17af4ed05880d4245e486481f73fcb4'
      platforms: [
        'linux/amd64'
      ]
    }
  }
  dependsOn: [
    registryCreds
  ]
}

resource resultContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'result'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'result/server.js#L74'
    containers: {
      result: {
        image: resultImage.properties.imageReference
        ports: {
          http: {
            containerPort: 80
          }
        }
        env: {
          NODE_EXTRA_CA_CERTS: {
            value: '/etc/ssl/rds/postgres/ca.pem'
          }
        }
        volumeMounts: [
          {
            volumeName: 'postgresDbCa'
            mountPath: '/etc/ssl/rds/postgres'
          }
        ]
      }
    }
    volumes: {
      postgresDbCa: {
        secretName: '${length(postgresDb.name) <= 43 && postgresDb.name == toLower(postgresDb.name) ? postgresDb.name : '${toLower(take(postgresDb.name, 29))}-${uniqueString(postgresDb.name)}'}-postgresql-rds-ca'
      }
    }
  }
}

resource workerImage 'Radius.Compute/containerImages@2025-08-01-preview' = {
  name: 'worker-image'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'worker/Dockerfile#L11'
    build: {
      source: 'git::https://github.com/kachawla/example-voting-app.git//worker?ref=63e9150ca17af4ed05880d4245e486481f73fcb4'
      platforms: [
        'linux/amd64'
        'linux/arm64'
      ]
    }
  }
  dependsOn: [
    registryCreds
  ]
}

resource workerContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'worker'
  properties: {
    environment: environment
    application: exampleVotingApp.id
    codeReference: 'worker/Program.cs#L15'
    containers: {
      worker: {
        image: workerImage.properties.imageReference
        env: {
          SSL_CERT_FILE: {
            value: '/etc/ssl/rds/postgres/ca.pem'
          }
        }
        volumeMounts: [
          {
            volumeName: 'postgresDbCa'
            mountPath: '/etc/ssl/rds/postgres'
          }
        ]
      }
    }
    volumes: {
      postgresDbCa: {
        secretName: '${length(postgresDb.name) <= 43 && postgresDb.name == toLower(postgresDb.name) ? postgresDb.name : '${toLower(take(postgresDb.name, 29))}-${uniqueString(postgresDb.name)}'}-postgresql-rds-ca'
      }
    }
  }
  dependsOn: [
    redisCache
  ]
}
