;; ML-Based Tax Optimization Smart Contract

;; This contract uses machine learning predictions to optimize tax strategies for users.
;; It tracks income, deductions, tax rates, and provides ML-based recommendations for
;; tax optimization strategies. The contract manages tax profiles, calculates optimal
;; deduction timing, and predicts tax liabilities based on historical patterns.

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-invalid-rate (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-insufficient-data (err u106))

;; Maximum values for validation
(define-constant max-tax-rate u10000) ;; 100.00% represented as basis points
(define-constant min-confidence-threshold u7000) ;; 70% minimum confidence
(define-constant max-deduction-amount u1000000000) ;; 1 billion STX

;; data maps and vars

;; Stores user tax profiles with income and deduction information
(define-map tax-profiles
    { user: principal }
    {
        annual-income: uint,
        total-deductions: uint,
        tax-bracket: uint,
        last-optimization: uint,
        active: bool
    }
)

;; Stores ML model predictions for tax optimization
(define-map ml-predictions
    { user: principal, prediction-id: uint }
    {
        predicted-tax-liability: uint,
        recommended-deductions: uint,
        optimal-timing: uint,
        confidence-score: uint,
        timestamp: uint
    }
)

;; Tracks deduction categories and their ML-predicted effectiveness
(define-map deduction-categories
    { category-id: uint }
    {
        category-name: (string-ascii 50),
        avg-effectiveness: uint,
        usage-count: uint,
        ml-weight: uint
    }
)

;; Stores historical tax optimization results for training data
(define-map optimization-history
    { user: principal, year: uint }
    {
        actual-tax-paid: uint,
        predicted-tax: uint,
        savings-achieved: uint,
        accuracy-score: uint
    }
)

;; Tracks ML model performance metrics
(define-map model-metrics
    { model-version: uint }
    {
        accuracy: uint,
        total-predictions: uint,
        successful-optimizations: uint,
        last-updated: uint
    }
)

;; Global counter for prediction IDs
(define-data-var prediction-counter uint u0)

;; Current active ML model version
(define-data-var current-model-version uint u1)

;; Total number of registered users
(define-data-var total-users uint u0)

;; private functions

;; Calculates the tax liability based on income and bracket
(define-private (calculate-base-tax (income uint) (bracket uint))
    (let
        (
            (tax-amount (/ (* income bracket) u10000))
        )
        tax-amount
    )
)

;; Validates that a tax rate is within acceptable bounds
(define-private (is-valid-rate (rate uint))
    (and (> rate u0) (<= rate max-tax-rate))
)

;; Computes the effectiveness score of a deduction strategy
(define-private (compute-effectiveness (deduction uint) (income uint))
    (let
        (
            (deduction-ratio (/ (* deduction u10000) income))
        )
        (if (<= deduction-ratio u3000) ;; Max 30% deduction ratio
            deduction-ratio
            u3000
        )
    )
)

;; Validates ML prediction confidence meets threshold
(define-private (is-confidence-acceptable (confidence uint))
    (>= confidence min-confidence-threshold)
)

;; Calculates weighted score for optimization recommendation
(define-private (calculate-optimization-score 
    (income uint) 
    (deductions uint) 
    (bracket uint))
    (let
        (
            (base-tax (calculate-base-tax income bracket))
            (adjusted-income (- income deductions))
            (optimized-tax (calculate-base-tax adjusted-income bracket))
            (savings (- base-tax optimized-tax))
            (score (/ (* savings u10000) base-tax))
        )
        score
    )
)

;; public functions

;; Registers a new user tax profile in the system
;; @param annual-income: User's annual income in STX
;; @param tax-bracket: User's tax bracket in basis points (e.g., 2500 = 25%)
(define-public (register-tax-profile (annual-income uint) (tax-bracket uint))
    (let
        (
            (user tx-sender)
            (existing-profile (map-get? tax-profiles { user: user }))
        )
        ;; Validate input parameters
        (asserts! (> annual-income u0) err-invalid-amount)
        (asserts! (is-valid-rate tax-bracket) err-invalid-rate)
        (asserts! (is-none existing-profile) err-already-exists)
        
        ;; Create new tax profile
        (map-set tax-profiles
            { user: user }
            {
                annual-income: annual-income,
                total-deductions: u0,
                tax-bracket: tax-bracket,
                last-optimization: block-height,
                active: true
            }
        )
        
        ;; Increment total users counter
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

;; Updates an existing user's tax profile with new income or bracket information
;; @param new-income: Updated annual income
;; @param new-bracket: Updated tax bracket
(define-public (update-tax-profile (new-income uint) (new-bracket uint))
    (let
        (
            (user tx-sender)
            (profile (unwrap! (map-get? tax-profiles { user: user }) err-not-found))
        )
        ;; Validate updates
        (asserts! (> new-income u0) err-invalid-amount)
        (asserts! (is-valid-rate new-bracket) err-invalid-rate)
        
        ;; Update profile with new values
        (map-set tax-profiles
            { user: user }
            (merge profile {
                annual-income: new-income,
                tax-bracket: new-bracket,
                last-optimization: block-height
            })
        )
        (ok true)
    )
)

;; Adds a deduction to the user's tax profile
;; @param deduction-amount: Amount to add to total deductions
(define-public (add-deduction (deduction-amount uint))
    (let
        (
            (user tx-sender)
            (profile (unwrap! (map-get? tax-profiles { user: user }) err-not-found))
            (current-deductions (get total-deductions profile))
            (new-total (+ current-deductions deduction-amount))
        )
        ;; Validate deduction amount
        (asserts! (> deduction-amount u0) err-invalid-amount)
        (asserts! (<= new-total max-deduction-amount) err-invalid-amount)
        
        ;; Update deductions
        (map-set tax-profiles
            { user: user }
            (merge profile { total-deductions: new-total })
        )
        (ok new-total)
    )
)

;; Registers a new deduction category with ML weighting
;; @param category-id: Unique identifier for the category
;; @param name: Category name
;; @param weight: ML weight for optimization calculations
(define-public (register-deduction-category 
    (category-id uint) 
    (name (string-ascii 50)) 
    (weight uint))
    (begin
        ;; Only contract owner can register categories
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= weight u10000) err-invalid-amount)
        
        (map-set deduction-categories
            { category-id: category-id }
            {
                category-name: name,
                avg-effectiveness: u0,
                usage-count: u0,
                ml-weight: weight
            }
        )
        (ok true)
    )
)

;; Generates an ML-based tax optimization prediction for a user
;; @param user: Principal to generate prediction for
;; @param recommended-deductions: ML-recommended deduction amount
;; @param confidence: Confidence score of the prediction (basis points)
(define-public (generate-ml-prediction 
    (user principal) 
    (recommended-deductions uint) 
    (confidence uint))
    (let
        (
            (profile (unwrap! (map-get? tax-profiles { user: user }) err-not-found))
            (prediction-id (var-get prediction-counter))
            (income (get annual-income profile))
            (bracket (get tax-bracket profile))
            (current-deductions (get total-deductions profile))
            (total-recommended (+ current-deductions recommended-deductions))
            (predicted-liability (calculate-base-tax 
                (- income total-recommended) 
                bracket))
        )
        ;; Validate inputs
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-confidence-acceptable confidence) err-insufficient-data)
        
        ;; Store ML prediction
        (map-set ml-predictions
            { user: user, prediction-id: prediction-id }
            {
                predicted-tax-liability: predicted-liability,
                recommended-deductions: recommended-deductions,
                optimal-timing: block-height,
                confidence-score: confidence,
                timestamp: block-height
            }
        )
        
        ;; Increment prediction counter
        (var-set prediction-counter (+ prediction-id u1))
        (ok prediction-id)
    )
)

;; Records the actual tax outcome for ML model training and improvement
;; This function compares predicted vs actual results to improve model accuracy
;; @param year: Tax year for the record
;; @param actual-tax: Actual tax amount paid
;; @param predicted-tax: Previously predicted tax amount
(define-public (record-tax-outcome 
    (year uint) 
    (actual-tax uint) 
    (predicted-tax uint))
    (let
        (
            (user tx-sender)
            (profile (unwrap! (map-get? tax-profiles { user: user }) err-not-found))
            (base-tax (calculate-base-tax 
                (get annual-income profile) 
                (get tax-bracket profile)))
            (savings (if (> base-tax actual-tax) 
                (- base-tax actual-tax) 
                u0))
            (prediction-error (if (> predicted-tax actual-tax)
                (- predicted-tax actual-tax)
                (- actual-tax predicted-tax)))
            (accuracy (if (> predicted-tax u0)
                (- u10000 (/ (* prediction-error u10000) predicted-tax))
                u0))
            (model-ver (var-get current-model-version))
            (current-metrics (default-to
                {
                    accuracy: u0,
                    total-predictions: u0,
                    successful-optimizations: u0,
                    last-updated: u0
                }
                (map-get? model-metrics { model-version: model-ver })))
        )
        ;; Validate that actual tax is reasonable
        (asserts! (> actual-tax u0) err-invalid-amount)
        (asserts! (> year u0) err-invalid-amount)
        
        ;; Store optimization history for this user and year
        (map-set optimization-history
            { user: user, year: year }
            {
                actual-tax-paid: actual-tax,
                predicted-tax: predicted-tax,
                savings-achieved: savings,
                accuracy-score: accuracy
            }
        )
        
        ;; Update model metrics with new data point
        (map-set model-metrics
            { model-version: model-ver }
            {
                accuracy: (/ (+ (* (get accuracy current-metrics) 
                    (get total-predictions current-metrics)) accuracy)
                    (+ (get total-predictions current-metrics) u1)),
                total-predictions: (+ (get total-predictions current-metrics) u1),
                successful-optimizations: (if (> savings u0)
                    (+ (get successful-optimizations current-metrics) u1)
                    (get successful-optimizations current-metrics)),
                last-updated: block-height
            }
        )
        
        (ok { savings: savings, accuracy: accuracy })
    )
)


