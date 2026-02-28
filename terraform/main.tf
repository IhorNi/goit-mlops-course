terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 6.0"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project   = "mlops-course"
      ManagedBy = "terraform"
    }
  }
}

# ─── IAM: Lambda ────────────────────────────────────────────────────────────

resource "aws_iam_role" "lambda_role" {
  name = "${var.project_name}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# ─── IAM: Step Functions ─────────────────────────────────────────────────────

resource "aws_iam_role" "sfn_role" {
  name = "${var.project_name}-sfn-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "states.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "sfn_invoke_lambda" {
  name = "${var.project_name}-sfn-invoke-lambda"
  role = aws_iam_role.sfn_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "lambda:InvokeFunction"
      Resource = [
        aws_lambda_function.validate.arn,
        aws_lambda_function.log_metrics.arn,
      ]
    }]
  })
}

# ─── Lambda Functions ─────────────────────────────────────────────────────────

resource "aws_lambda_function" "validate" {
  function_name = "${var.project_name}-validate"
  filename      = "${path.module}/lambda/validate.zip"
  handler       = "validate.lambda_handler"
  runtime       = "python3.12"
  role          = aws_iam_role.lambda_role.arn

  source_code_hash = filebase64sha256("${path.module}/lambda/validate.zip")
}

resource "aws_lambda_function" "log_metrics" {
  function_name = "${var.project_name}-log-metrics"
  filename      = "${path.module}/lambda/log_metrics.zip"
  handler       = "log_metrics.lambda_handler"
  runtime       = "python3.12"
  role          = aws_iam_role.lambda_role.arn

  source_code_hash = filebase64sha256("${path.module}/lambda/log_metrics.zip")
}

# ─── Step Function ────────────────────────────────────────────────────────────

resource "aws_sfn_state_machine" "train_pipeline" {
  name     = "${var.project_name}-pipeline"
  role_arn = aws_iam_role.sfn_role.arn
  type     = "STANDARD"

  definition = jsonencode({
    Comment = "ML training pipeline: validate data then log metrics"
    StartAt = "ValidateData"
    States = {
      ValidateData = {
        Type     = "Task"
        Resource = aws_lambda_function.validate.arn
        Next     = "LogMetrics"
      }
      LogMetrics = {
        Type     = "Task"
        Resource = aws_lambda_function.log_metrics.arn
        End      = true
      }
    }
  })
}

# ─── Outputs ─────────────────────────────────────────────────────────────────

output "state_machine_arn" {
  description = "ARN of the Step Function state machine (use as STATE_MACHINE_ARN in GitLab CI)"
  value       = aws_sfn_state_machine.train_pipeline.arn
}