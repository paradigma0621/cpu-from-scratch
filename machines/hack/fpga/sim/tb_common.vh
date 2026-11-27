// Tarefas de verificação compartilhadas pelos testbenches gerados por tst2v.py.
integer errors = 0;
integer row_errors = 0;

task chk(input integer row, input [8*16-1:0] name, input [31:0] actual, input [31:0] expected);
    begin
        if (actual[15:0] !== expected[15:0]) begin
            if (row_errors == 0) $display("FALHA na linha %0d do .cmp:", row);
            $display("    %0s: obtido %0d, esperado %0d", name, actual[15:0], expected[15:0]);
            row_errors = row_errors + 1;
        end
    end
endtask

task row_done(input integer row, input [8*200-1:0] line);
    begin
        if (row_errors) begin
            $display("    esperado: %0s", line);
            errors = errors + 1;
        end
        row_errors = 0;
    end
endtask

task report(input [8*32-1:0] test_name);
    begin
        if (errors == 0) $display("PASSOU  %0s", test_name);
        else             $display("FALHOU  %0s (%0d linhas divergentes)", test_name, errors);
    end
endtask
