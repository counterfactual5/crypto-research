#!/usr/bin/perl
# tests/perl/prose_numbers.t — a number written with a unit only matches a source number of the same kind, and
# [推断] exempts its own sentence only.
use strict;
use warnings;
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger qw(numbers_in_prose fact_number orphan_text_numbers);

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub bad { my ($text, @pool) = @_; return join ' ', orphan_text_numbers($text, \@pool) }

my @days = numbers_in_prose('近 30 天销毁放缓，2027 年有一笔解锁');
ok_('a day count does not back a percentage', bad('年化通胀约 30%', @days) eq '30%');
ok_('a year does not back a multiple', bad('回购倍数约 2027 倍', @days) eq '2027倍');
ok_('a percentage backs a percentage', bad('费用的 97% 用于回购', numbers_in_prose('97% 的手续费回购')) eq '');
ok_('a range lends its unit to the first end', bad('费率 5% 起', numbers_in_prose('费率 5-10%')) eq '');
ok_('money does not back a count', bad('解锁 50 万枚', numbers_in_prose('费用约 50 万美元')) eq '50万枚');
ok_('a dollar sign is money', bad('价格 2080 美元', numbers_in_prose('报价 $2080')) eq '');
ok_('a scale-only source backs a count', bad('总量 10 亿枚', numbers_in_prose('总量 10 亿')) eq '');
ok_('a USD fact backs money', bad('日成交 2080 万美元', fact_number(20800000, 'USD')) eq '');
ok_('a USD fact does not back a percentage', bad('占比 55%', fact_number(55, 'USD')) eq '55%');
ok_('a 枚 fact backs a count', bad('流通约 158 万枚', fact_number(1580635, '枚')) eq '');
ok_('[推断] exempts its own sentence', bad('[推断] 年化或达 9%。', ()) eq '');
ok_('[推断] leaves the other sentences checked', bad('[推断] 年化或达 9%。回购占比 41%。', ()) eq '41%');
exit($fail ? 1 : 0);
