can you do some research and see if this sqs has cross account access? If it does we need include prod account access as well 
elis-ets-document-classification-events-smktest-sqs-dlq
####################
export AWS_PAGER=""
export REGION="us-east-1"
export QUEUE_NAME="elis-ets-document-classification-events-smktest-sqs-dlq"
export QUEUE_URL="https://sqs.us-east-1.amazonaws.com/314410645069/$QUEUE_NAME"
export QUEUE_ARN="arn:aws:sqs:us-east-1:314410645069:$QUEUE_NAME"

aws sqs get-queue-attributes --queue-url https://sqs.us-east-1.amazonaws.com/314410645069/elis-ets-document-classification-events-smktest-sqs-dlq --attribute-names Policy --region us-east-1 --query 'Attributes.Policy' --output text | jq .

773 sqs % aws sqs get-queue-attributes --queue-url https://sqs.us-east-1.amazonaws.com/314410645069/elis-ets-document-classification-events-smktest-sqs-dlq --attribute-names Policy --region us-east-1 --query 'Attributes.Policy' --output text | jq .

{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "",
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::314410645069:root"
      },
      "Action": "sqs:*",
      "Resource": "arn:aws:sqs:us-east-1:314410645069:elis-ets-document-classification-events-smktest-sqs-dlq"
    }
  ]
}





######################################################

aws sqs list-queues --region us-east-1 --output table

export AWS_PAGER=""

OUTPUT="$HOME/REPOS/sqs_nonprod_inventory.csv"

echo "QueueName,QueueARN,CreatedWith,ManagedBy,Environment,Ticket,POC,GitReference,Tags" > "$OUTPUT"

aws sqs list-queues --region us-east-1 --output json | jq -r '.QueueUrls[]?' | while IFS= read -r URL; do

    NAME="${URL##*/}"

    echo "Processing: $NAME"

    ARN=$(aws sqs get-queue-attributes --queue-url "$URL" --attribute-names QueueArn --region us-east-1 --query 'Attributes.QueueArn' --output text) || continue

    GIT_REF=$(git -C "$HOME/REPOS/cloudops" grep -l -F "$NAME" -- '*.tf' '*.tfvars' | paste -sd ';' -)

    aws sqs list-queue-tags --queue-url "$URL" --region us-east-1 --output json |
    jq -r --arg name "$NAME" --arg arn "$ARN" --arg git "$GIT_REF" '
        (.Tags // {}) as $t |
        [
            $name,
            $arn,
            ($t.CreatedWith // "Unknown"),
            ($t.ManagedBy // "Unknown"),
            ($t.Environment // $t.environment // $t.op_env // ""),
            ($t.Tickets // $t.Ticket // ""),
            ($t.POC // $t["ECS:Poc"] // ""),
            $git,
            ($t | tojson)
        ] | @csv
    ' >> "$OUTPUT"

done

echo "========================================"
echo "SQS INVENTORY SUMMARY"
echo "========================================"
echo "Environment    : Nonprod"
echo "Region         : us-east-1"
echo "Queues exported: $(($(wc -l < "$OUTPUT") - 1))"
echo "Report location: $OUTPUT"
echo "========================================"




#####################################################

export AWS_PAGER=""
export AWS_RETRY_MODE="standard"
export AWS_MAX_ATTEMPTS=5

REGION="us-east-1"
OUTPUT="$HOME/REPOS/sqs_nonprod_inventory.csv"
ERROR_LOG="$HOME/REPOS/sqs_inventory_errors.log"
REPO="$HOME/REPOS/cloudops"

(
    QUEUES=$(aws sqs list-queues --region "$REGION" --output json) || exit 1

    TOTAL=$(printf '%s\n' "$QUEUES" | jq '(.QueueUrls // []) | length')

    echo "QueueName,QueueARN,CreatedWith,ManagedBy,Environment,Ticket,POC,GitReference,Tags,ExportStatus" > "$OUTPUT"

    : > "$ERROR_LOG"

    printf '%s\n' "$QUEUES" | jq -r '.QueueUrls[]?' |
    while IFS= read -r URL; do

        NAME="${URL##*/}"
        STATUS="SUCCESS"

        echo "Processing: $NAME"

        if ! ARN=$(aws sqs get-queue-attributes \
            --queue-url "$URL" \
            --attribute-names QueueArn \
            --region "$REGION" \
            --query 'Attributes.QueueArn' \
            --output text 2>> "$ERROR_LOG"); then

            ARN="Unavailable"
            STATUS="ATTRIBUTES_FAILED"
            echo "$NAME: Attribute retrieval failed" >> "$ERROR_LOG"
        fi

        if ! TAGS=$(aws sqs list-queue-tags \
            --queue-url "$URL" \
            --region "$REGION" \
            --output json 2>> "$ERROR_LOG"); then

            TAGS='{}'
            STATUS="${STATUS};TAGS_FAILED"
            echo "$NAME: Tag retrieval failed" >> "$ERROR_LOG"
        fi

        GIT_REF=$(git -C "$REPO" grep -l -F "$NAME" -- '*.tf' '*.tfvars' | paste -sd ';' -)

        if ! printf '%s\n' "$TAGS" | jq -e 'type == "object"' >/dev/null 2>&1; then
            TAGS='{}'
            STATUS="${STATUS};INVALID_JSON"
        fi

        printf '%s\n' "$TAGS" |
        jq -r \
            --arg name "$NAME" \
            --arg arn "$ARN" \
            --arg git "$GIT_REF" \
            --arg status "$STATUS" '
            (.Tags // {}) as $t |
            [
                $name,
                $arn,
                ($t.CreatedWith // "Unknown"),
                ($t.ManagedBy // "Unknown"),
                ($t.Environment // $t.environment // $t.op_env // ""),
                ($t.Tickets // $t.Ticket // ""),
                ($t.POC // $t["ECS:Poc"] // ""),
                $git,
                ($t | tojson),
                $status
            ] | @csv
        ' >> "$OUTPUT"

    done

    EXPORTED=$(($(wc -l < "$OUTPUT") - 1))
    FAILED=$(grep -c 'FAILED\|INVALID_JSON' "$OUTPUT" || true)

    echo "========================================"
    echo "SQS INVENTORY SUMMARY"
    echo "========================================"
    echo "Environment     : Nonprod"
    echo "Region          : $REGION"
    echo "Total queues    : $TOTAL"
    echo "Queues exported : $EXPORTED"
    echo "Missing queues  : $((TOTAL - EXPORTED))"
    echo "Partial exports : $FAILED"
    echo "Report location : $OUTPUT"
    echo "Error log       : $ERROR_LOG"
    echo "========================================"
)


################PROD #################################
export AWS_PAGER=""
export AWS_RETRY_MODE="standard"
export AWS_MAX_ATTEMPTS=5

REGION="us-east-1"
OUTPUT="$HOME/REPOS/sqs_prod_inventory.csv"
ERROR_LOG="$HOME/REPOS/sqs_prod_inventory_errors.log"
REPO="$HOME/REPOS/cloudops"

(
    QUEUES=$(aws sqs list-queues --region "$REGION" --output json) || exit 1

    TOTAL=$(printf '%s\n' "$QUEUES" | jq '(.QueueUrls // []) | length')

    echo "QueueName,QueueARN,CreatedWith,ManagedBy,Environment,Ticket,POC,GitReference,Tags,ExportStatus" > "$OUTPUT"

    : > "$ERROR_LOG"

    printf '%s\n' "$QUEUES" | jq -r '.QueueUrls[]?' |
    while IFS= read -r URL; do

        NAME="${URL##*/}"
        STATUS="SUCCESS"

        echo "Processing: $NAME"

        if ! ARN=$(aws sqs get-queue-attributes \
            --queue-url "$URL" \
            --attribute-names QueueArn \
            --region "$REGION" \
            --query 'Attributes.QueueArn' \
            --output text 2>> "$ERROR_LOG"); then

            ARN="Unavailable"
            STATUS="ATTRIBUTES_FAILED"
            echo "$NAME: Attribute retrieval failed" >> "$ERROR_LOG"
        fi

        if ! TAGS=$(aws sqs list-queue-tags \
            --queue-url "$URL" \
            --region "$REGION" \
            --output json 2>> "$ERROR_LOG"); then

            TAGS='{}'
            STATUS="${STATUS};TAGS_FAILED"
            echo "$NAME: Tag retrieval failed" >> "$ERROR_LOG"
        fi

        GIT_REF=$(git -C "$REPO" grep -l -F "$NAME" -- '*.tf' '*.tfvars' | paste -sd ';' -)

        if ! printf '%s\n' "$TAGS" | jq -e 'type == "object"' >/dev/null 2>&1; then
            TAGS='{}'
            STATUS="${STATUS};INVALID_JSON"
        fi

        printf '%s\n' "$TAGS" |
        jq -r \
            --arg name "$NAME" \
            --arg arn "$ARN" \
            --arg git "$GIT_REF" \
            --arg status "$STATUS" '
            (.Tags // {}) as $t |
            [
                $name,
                $arn,
                ($t.CreatedWith // "Unknown"),
                ($t.ManagedBy // "Unknown"),
                ($t.Environment // $t.environment // $t.op_env // ""),
                ($t.Tickets // $t.Ticket // ""),
                ($t.POC // $t["ECS:Poc"] // ""),
                $git,
                ($t | tojson),
                $status
            ] | @csv
        ' >> "$OUTPUT"

    done

    EXPORTED=$(($(wc -l < "$OUTPUT") - 1))
    FAILED=$(grep -c 'FAILED\|INVALID_JSON' "$OUTPUT" || true)

    echo "========================================"
    echo "SQS INVENTORY SUMMARY"
    echo "========================================"
    echo "Environment     : Prod"
    echo "Region          : $REGION"
    echo "Total queues    : $TOTAL"
    echo "Queues exported : $EXPORTED"
    echo "Missing queues  : $((TOTAL - EXPORTED))"
    echo "Partial exports : $FAILED"
    echo "Report location : $OUTPUT"
    echo "Error log       : $ERROR_LOG"
    echo "========================================"
)
