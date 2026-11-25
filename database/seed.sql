INSERT INTO categories (name, transaction_type) VALUES
('Salary','income'), ('Freelance','income'), ('Food','expense'),
('Transport','expense'), ('Shopping','expense'), ('Education','expense'),
('Housing','expense'), ('Healthcare','expense'), ('Entertainment','expense'),
('Utilities','expense'), ('Other','expense')
ON CONFLICT (name) DO NOTHING;
